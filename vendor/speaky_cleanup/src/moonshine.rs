use crate::onnx::{dequant_u8_table, find_node_weight, parse_onnx, softmax_row, QLinear, RawTensor};
use serde_json::Value;
use std::collections::HashMap;
use std::fs;
use std::path::Path;

const D_MODEL: usize = 288;
const N_HEADS: usize = 8;
const D_KV: usize = 36;
const ROTARY_DIM: usize = 32;
const N_LAYERS: usize = 6;
const VOCAB_SIZE: usize = 32768;

struct Conv1d {
    out_ch: usize,
    in_ch: usize,
    kernel: usize,
    stride: usize,
    weights: Vec<f32>, // [out_ch, in_ch, kernel]
    bias: Option<Vec<f32>>,
}

impl Conv1d {
    fn from_quantized(
        inits: &HashMap<String, RawTensor>,
        prefix: &str,
        stride: usize,
    ) -> Result<Self, String> {
        let qt = &inits[&format!("{prefix}.weight_quantized")];
        let out_ch = qt.dims[0];
        let in_ch = qt.dims[1];
        let kernel = qt.dims[2];
        let scale = inits[&format!("{prefix}.weight_scale")].floats[0];
        let zp = inits
            .get(&format!("{prefix}.weight_zero_point"))
            .and_then(|t| t.floats.first().copied())
            .unwrap_or(0.0);
        let weights: Vec<f32> = qt
            .raw
            .iter()
            .map(|&b| ((b as i8) as f32) * scale + zp)
            .collect();
        let bias = inits
            .get(&format!("{prefix}.bias"))
            .map(|t| t.floats.clone());
        Ok(Self {
            out_ch,
            in_ch,
            kernel,
            stride,
            weights,
            bias,
        })
    }

    // x: [in_ch, len] -> out: [out_ch, out_len]
    fn forward(&self, x: &[f32], in_len: usize) -> (Vec<f32>, usize) {
        if in_len < self.kernel {
            return (Vec::new(), 0);
        }
        let out_len = (in_len - self.kernel) / self.stride + 1;
        let mut out = vec![0.0f32; self.out_ch * out_len];
        for oc in 0..self.out_ch {
            let bias_v = self.bias.as_ref().map(|b| b[oc]).unwrap_or(0.0);
            let w_oc = &self.weights[oc * self.in_ch * self.kernel..(oc + 1) * self.in_ch * self.kernel];
            let o_row = &mut out[oc * out_len..(oc + 1) * out_len];
            for oi in 0..out_len {
                let start = oi * self.stride;
                let mut sum = bias_v;
                for ic in 0..self.in_ch {
                    let x_slice = &x[ic * in_len + start..ic * in_len + start + self.kernel];
                    let w_slice = &w_oc[ic * self.kernel..(ic + 1) * self.kernel];
                    for k in 0..self.kernel {
                        sum += x_slice[k] * w_slice[k];
                    }
                }
                o_row[oi] = sum;
            }
        }
        (out, out_len)
    }
}

fn layer_norm(x: &[f32], m: usize, d: usize, w: &[f32]) -> Vec<f32> {
    let mut out = vec![0.0f32; m * d];
    for r in 0..m {
        let xr = &x[r * d..(r + 1) * d];
        let or = &mut out[r * d..(r + 1) * d];
        let mean: f32 = xr.iter().sum::<f32>() / d as f32;
        let mut var = 0.0f32;
        for &v in xr {
            let diff = v - mean;
            var += diff * diff;
        }
        let inv = 1.0f32 / ((var / d as f32) + 1e-5f32).sqrt();
        for i in 0..d {
            or[i] = (xr[i] - mean) * inv * w[i];
        }
    }
    out
}

fn gelu_erf(x: f32) -> f32 {
    // Abramowitz & Stegun erf approximation (max err < 1.5e-7) so zero extra crates needed.
    let z = x * std::f32::consts::FRAC_1_SQRT_2;
    let sgn = if z < 0.0 { -1.0f32 } else { 1.0f32 };
    let az = z.abs();
    let t = 1.0f32 / (1.0f32 + 0.3275911f32 * az);
    let y = 1.0f32
        - (((((1.061405429f32 * t - 1.453152027f32) * t) + 1.421413741f32) * t
            - 0.284496736f32)
            * t
            + 0.254829592f32)
            * t
            * (-az * az).exp();
    0.5f32 * x * (1.0f32 + sgn * y)
}

fn silu(x: f32) -> f32 {
    x / (1.0f32 + (-x).exp())
}

fn apply_rope(vec: &mut [f32], pos: usize) {
    // Interleaved pairs (2i, 2i+1) for i in 0..(ROTARY_DIM/2); tail dims unrotated.
    for pair in 0..(ROTARY_DIM / 2) {
        let freq = 10000.0f32.powf(-(2.0f32 * pair as f32) / ROTARY_DIM as f32);
        let theta = (pos as f32) * freq;
        let (sin_t, cos_t) = theta.sin_cos();
        let x0 = vec[2 * pair];
        let x1 = vec[2 * pair + 1];
        vec[2 * pair] = x0 * cos_t - x1 * sin_t;
        vec[2 * pair + 1] = x1 * cos_t + x0 * sin_t;
    }
}

struct EncAttn {
    q: QLinear,
    k: QLinear,
    v: QLinear,
    o: QLinear,
}

struct EncLayer {
    ln0: Vec<f32>,
    attn: EncAttn,
    ln1: Vec<f32>,
    fc1: QLinear,
    fc2: QLinear,
}

struct DecLayer {
    ln0: Vec<f32>,
    self_attn: EncAttn,
    ln1: Vec<f32>,
    cross_attn: EncAttn,
    ln2: Vec<f32>,
    up_proj: QLinear,
    down_proj: QLinear,
}

fn run_attn(
    attn: &EncAttn,
    q_proj: &mut [f32], // [q_len, D_MODEL]
    q_len: usize,
    q_pos_offset: usize,
    k_proj: &[f32], // [kv_len, D_MODEL]
    v_proj: &[f32], // [kv_len, D_MODEL]
    kv_len: usize,
    rope_q_and_k: bool,
) -> Vec<f32> {
    if rope_q_and_k {
        for qi in 0..q_len {
            let pos = q_pos_offset + qi;
            for h in 0..N_HEADS {
                let off = qi * D_MODEL + h * D_KV;
                apply_rope(&mut q_proj[off..off + D_KV], pos);
            }
        }
    }

    let inv_sqrt_d = 1.0f32 / (D_KV as f32).sqrt();
    let mut ctx = vec![0.0f32; q_len * D_MODEL];
    for h in 0..N_HEADS {
        let h_off = h * D_KV;
        for qi in 0..q_len {
            let q_slice = &q_proj[qi * D_MODEL + h_off..qi * D_MODEL + h_off + D_KV];
            let mut scores = vec![0.0f32; kv_len];
            for kj in 0..kv_len {
                let k_slice = &k_proj[kj * D_MODEL + h_off..kj * D_MODEL + h_off + D_KV];
                let mut dot = 0.0f32;
                for d in 0..D_KV {
                    dot += q_slice[d] * k_slice[d];
                }
                scores[kj] = dot * inv_sqrt_d;
            }
            softmax_row(&mut scores);
            let out_slice = &mut ctx[qi * D_MODEL + h_off..qi * D_MODEL + h_off + D_KV];
            for kj in 0..kv_len {
                let w = scores[kj];
                if w == 0.0 {
                    continue;
                }
                let v_slice = &v_proj[kj * D_MODEL + h_off..kj * D_MODEL + h_off + D_KV];
                for d in 0..D_KV {
                    out_slice[d] += w * v_slice[d];
                }
            }
        }
    }
    attn.o.forward(&ctx, q_len)
}

struct BpeDecoder {
    id_to_piece: HashMap<u32, String>,
}

impl BpeDecoder {
    fn from_file(path: &Path) -> Result<Self, String> {
        let s = fs::read_to_string(path).map_err(|e| format!("read tokenizer: {e}"))?;
        let v: Value = serde_json::from_str(&s).map_err(|e| format!("parse tokenizer: {e}"))?;
        let obj = v["model"]["vocab"]
            .as_object()
            .ok_or_else(|| "missing BPE vocab".to_string())?;
        let mut id_to_piece = HashMap::with_capacity(obj.len());
        for (piece, id_val) in obj {
            if let Some(id) = id_val.as_u64() {
                id_to_piece.insert(id as u32, piece.clone());
            }
        }
        Ok(Self { id_to_piece })
    }

    fn decode(&self, ids: &[u32]) -> String {
        let mut bytes: Vec<u8> = Vec::new();
        for &id in ids {
            if id <= 2 {
                continue;
            }
            if let Some(piece) = self.id_to_piece.get(&id) {
                if piece.starts_with("<0x") && piece.ends_with('>') && piece.len() == 6 {
                    if let Ok(b) = u8::from_str_radix(&piece[3..5], 16) {
                        bytes.push(b);
                        continue;
                    }
                }
                let replaced = piece.replace('▁', " ");
                bytes.extend_from_slice(replaced.as_bytes());
            }
        }
        String::from_utf8_lossy(&bytes).trim().to_string()
    }
}

pub struct SpeakyMoonshineModel {
    tok: BpeDecoder,
    conv1: Conv1d,
    gn_scale: Vec<f32>,
    gn_bias: Vec<f32>,
    conv2: Conv1d,
    conv3: Conv1d,
    enc_layers: Vec<EncLayer>,
    enc_final_ln: Vec<f32>,
    emb: Vec<f32>, // [VOCAB_SIZE, D_MODEL]
    dec_layers: Vec<DecLayer>,
    dec_final_ln: Vec<f32>,
}

impl SpeakyMoonshineModel {
    pub fn load(model_dir: &str) -> Result<Self, String> {
        let dir = Path::new(model_dir);
        let tok = BpeDecoder::from_file(&dir.join("tokenizer.json"))?;
        let enc = parse_onnx(&dir.join("encoder_model_quantized.onnx"))?;
        let dec = parse_onnx(&dir.join("decoder_model_quantized.onnx"))?;

        let conv1 = Conv1d::from_quantized(&enc.inits, "conv1", 64)?;
        let conv2 = Conv1d::from_quantized(&enc.inits, "conv2", 3)?;
        let conv3 = Conv1d::from_quantized(&enc.inits, "conv3", 2)?;

        let gn_scale = enc
            .inits
            .values()
            .find(|t| t.dims == [D_MODEL, 1] && t.floats.iter().all(|&x| x >= 0.0))
            .map(|t| t.floats.clone())
            .or_else(|| enc.inits.get("onnx::Mul_1488").map(|t| t.floats.clone()))
            .ok_or_else(|| "missing groupnorm scale".to_string())?;
        let gn_bias = enc
            .inits
            .get("onnx::Add_1489")
            .or_else(|| enc.inits.values().find(|t| t.dims == [D_MODEL, 1] && t.floats.iter().any(|&x| x < 0.0)))
            .map(|t| t.floats.clone())
            .ok_or_else(|| "missing groupnorm bias".to_string())?;

        let mut enc_layers = Vec::with_capacity(N_LAYERS);
        for b in 0..N_LAYERS {
            let pfx = format!("/layers.{b}/");
            let w = |sub: &str, bias_name: Option<&str>| -> Result<QLinear, String> {
                let key = format!("{pfx}{sub}");
                let wn = find_node_weight(&enc.matmul_nodes, &key)
                    .ok_or_else(|| format!("missing encoder node {key}"))?;
                QLinear::from_weight_tensor(&enc.inits, wn, bias_name)
            };
            enc_layers.push(EncLayer {
                ln0: enc.inits[&format!("layers.{b}.input_layernorm.weight")]
                    .floats
                    .clone(),
                attn: EncAttn {
                    q: w("self_attn/q_proj/", None)?,
                    k: w("self_attn/k_proj/", None)?,
                    v: w("self_attn/v_proj/", None)?,
                    o: w("self_attn/dense/", None)?,
                },
                ln1: enc.inits[&format!("layers.{b}.post_attention_layernorm.weight")]
                    .floats
                    .clone(),
                fc1: w("mlp/fc1/", Some(&format!("layers.{b}.mlp.fc1.bias")))?,
                fc2: w("mlp/fc2/", Some(&format!("layers.{b}.mlp.fc2.bias")))?,
            });
        }
        let enc_final_ln = enc.inits["layer_norm.weight"].floats.clone();

        let emb_t = &dec.inits["model.decoder.embed_tokens.weight_quantized"];
        let emb_scale = dec.inits["model.decoder.embed_tokens.weight_scale"].floats[0];
        let emb_zp = *dec.inits["model.decoder.embed_tokens.weight_zero_point"]
            .ints
            .first()
            .unwrap_or(&0) as f32;
        let emb = dequant_u8_table(emb_t, emb_scale, emb_zp);

        let mut dec_layers = Vec::with_capacity(N_LAYERS);
        for b in 0..N_LAYERS {
            let pfx = format!("/model/decoder/layers.{b}/");
            let w = |sub: &str, bias_name: Option<&str>| -> Result<QLinear, String> {
                let key = format!("{pfx}{sub}");
                let wn = find_node_weight(&dec.matmul_nodes, &key)
                    .ok_or_else(|| format!("missing decoder node {key}"))?;
                QLinear::from_weight_tensor(&dec.inits, wn, bias_name)
            };
            dec_layers.push(DecLayer {
                ln0: dec.inits[&format!("model.decoder.layers.{b}.input_layernorm.weight")]
                    .floats
                    .clone(),
                self_attn: EncAttn {
                    q: w("self_attn/q_proj/", None)?,
                    k: w("self_attn/k_proj/", None)?,
                    v: w("self_attn/v_proj/", None)?,
                    o: w("self_attn/dense/", None)?,
                },
                ln1: dec.inits[&format!("model.decoder.layers.{b}.post_attention_layernorm.weight")]
                    .floats
                    .clone(),
                cross_attn: EncAttn {
                    q: w("encoder_attn/q_proj/", None)?,
                    k: w("encoder_attn/k_proj/", None)?,
                    v: w("encoder_attn/v_proj/", None)?,
                    o: w("encoder_attn/dense/", None)?,
                },
                ln2: dec.inits[&format!("model.decoder.layers.{b}.final_layernorm.weight")]
                    .floats
                    .clone(),
                up_proj: w("mlp/up_proj/", Some(&format!("model.decoder.layers.{b}.mlp.up_proj.bias")))?,
                down_proj: w("mlp/down_proj/", Some(&format!("model.decoder.layers.{b}.mlp.down_proj.bias")))?,
            });
        }
        let dec_final_ln = dec.inits["model.decoder.norm.weight"].floats.clone();

        Ok(Self {
            tok,
            conv1,
            gn_scale,
            gn_bias,
            conv2,
            conv3,
            enc_layers,
            enc_final_ln,
            emb,
            dec_layers,
            dec_final_ln,
        })
    }

    pub fn transcribe(&self, samples: &[f32]) -> String {
        // Moonshine requires enough samples to survive conv1/conv2/conv3 strides (~0.25s min).
        let mut padded;
        let audio = if samples.len() < 4000 {
            padded = samples.to_vec();
            padded.resize(4000, 0.0);
            &padded[..]
        } else {
            samples
        };

        let (mut c1, l1) = self.conv1.forward(audio, audio.len());
        if l1 == 0 {
            return String::new();
        }
        for v in &mut c1 {
            *v = v.tanh();
        }

        // GroupNorm(num_groups=1, num_channels=288)
        let n_elem = c1.len() as f32;
        let mean = c1.iter().sum::<f32>() / n_elem;
        let var = c1.iter().map(|&v| (v - mean) * (v - mean)).sum::<f32>() / n_elem;
        let inv_std = 1.0f32 / (var + 1e-5f32).sqrt();
        for ch in 0..D_MODEL {
            let sc = self.gn_scale[ch];
            let bs = self.gn_bias[ch];
            let row = &mut c1[ch * l1..(ch + 1) * l1];
            for v in row {
                *v = ((*v - mean) * inv_std) * sc + bs;
            }
        }

        let (mut c2, l2) = self.conv2.forward(&c1, l1);
        if l2 == 0 {
            return String::new();
        }
        for v in &mut c2 {
            *v = gelu_erf(*v);
        }

        let (mut c3, l3) = self.conv3.forward(&c2, l2);
        if l3 == 0 {
            return String::new();
        }
        for v in &mut c3 {
            *v = gelu_erf(*v);
        }

        // Transpose [D_MODEL, l3] -> [l3, D_MODEL]
        let slen = l3;
        let mut h = vec![0.0f32; slen * D_MODEL];
        for ch in 0..D_MODEL {
            for t in 0..slen {
                h[t * D_MODEL + ch] = c3[ch * slen + t];
            }
        }

        for layer in &self.enc_layers {
            let n0 = layer_norm(&h, slen, D_MODEL, &layer.ln0);
            let mut q = layer.attn.q.forward(&n0, slen);
            let mut k = layer.attn.k.forward(&n0, slen);
            let v = layer.attn.v.forward(&n0, slen);
            for kj in 0..slen {
                for hd in 0..N_HEADS {
                    let off = kj * D_MODEL + hd * D_KV;
                    apply_rope(&mut k[off..off + D_KV], kj);
                }
            }
            let a = run_attn(&layer.attn, &mut q, slen, 0, &k, &v, slen, true);
            for i in 0..h.len() {
                h[i] += a[i];
            }

            let n1 = layer_norm(&h, slen, D_MODEL, &layer.ln1);
            let mut f = layer.fc1.forward(&n1, slen);
            for val in &mut f {
                *val = gelu_erf(*val);
            }
            let o = layer.fc2.forward(&f, slen);
            for i in 0..h.len() {
                h[i] += o[i];
            }
        }
        let enc_out = layer_norm(&h, slen, D_MODEL, &self.enc_final_ln);

        // Precompute cross-attention K and V for all 6 decoder layers.
        let mut cross_kv: Vec<(Vec<f32>, Vec<f32>)> = Vec::with_capacity(N_LAYERS);
        for layer in &self.dec_layers {
            let ck = layer.cross_attn.k.forward(&enc_out, slen);
            let cv = layer.cross_attn.v.forward(&enc_out, slen);
            cross_kv.push((ck, cv));
        }

        let mut self_k_cache: Vec<Vec<f32>> = (0..N_LAYERS).map(|_| Vec::new()).collect();
        let mut self_v_cache: Vec<Vec<f32>> = (0..N_LAYERS).map(|_| Vec::new()).collect();

        // Cap tokens proportional to audio duration (~6 tokens/sec * safety factor) to prevent hallucination.
        let max_steps = ((audio.len() as f32 / 16000.0) * 12.0 + 16.0).clamp(16.0, 256.0) as usize;
        let mut out_ids = Vec::with_capacity(max_steps);
        let mut cur_token = 1u32; // <s> = decoder_start_token_id = 1

        for step in 0..max_steps {
            let idx = (cur_token as usize) * D_MODEL;
            let mut dh = vec![0.0f32; D_MODEL];
            if idx + D_MODEL <= self.emb.len() {
                dh.copy_from_slice(&self.emb[idx..idx + D_MODEL]);
            }

            for (bi, layer) in self.dec_layers.iter().enumerate() {
                let n0 = layer_norm(&dh, 1, D_MODEL, &layer.ln0);
                let mut q = layer.self_attn.q.forward(&n0, 1);
                let mut k_new = layer.self_attn.k.forward(&n0, 1);
                let v_new = layer.self_attn.v.forward(&n0, 1);
                for hd in 0..N_HEADS {
                    let off = hd * D_KV;
                    apply_rope(&mut k_new[off..off + D_KV], step);
                }
                self_k_cache[bi].extend_from_slice(&k_new);
                self_v_cache[bi].extend_from_slice(&v_new);
                let sa = run_attn(
                    &layer.self_attn,
                    &mut q,
                    1,
                    step,
                    &self_k_cache[bi],
                    &self_v_cache[bi],
                    step + 1,
                    true,
                );
                for i in 0..D_MODEL {
                    dh[i] += sa[i];
                }

                let n1 = layer_norm(&dh, 1, D_MODEL, &layer.ln1);
                let mut cq = layer.cross_attn.q.forward(&n1, 1);
                let ca = run_attn(
                    &layer.cross_attn,
                    &mut cq,
                    1,
                    step,
                    &cross_kv[bi].0,
                    &cross_kv[bi].1,
                    slen,
                    false,
                );
                for i in 0..D_MODEL {
                    dh[i] += ca[i];
                }

                let n2 = layer_norm(&dh, 1, D_MODEL, &layer.ln2);
                let up = layer.up_proj.forward(&n2, 1);
                let half = up.len() / 2;
                let mut gated = Vec::with_capacity(half);
                for i in 0..half {
                    gated.push(up[i] * silu(up[half + i]));
                }
                let o = layer.down_proj.forward(&gated, 1);
                for i in 0..D_MODEL {
                    dh[i] += o[i];
                }
            }

            let dnorm = layer_norm(&dh, 1, D_MODEL, &self.dec_final_ln);
            // Compute logits against tied embed_tokens table [VOCAB_SIZE, D_MODEL].
            let mut best_id = 2u32;
            let mut best_score = f32::NEG_INFINITY;
            for vid in 0..VOCAB_SIZE {
                let erow = &self.emb[vid * D_MODEL..(vid + 1) * D_MODEL];
                let mut dot = 0.0f32;
                for d in 0..D_MODEL {
                    dot += dnorm[d] * erow[d];
                }
                if dot > best_score {
                    best_score = dot;
                    best_id = vid as u32;
                }
            }

            if best_id == 2 {
                break; // </s>
            }
            let n_out = out_ids.len();
            if n_out >= 3 && out_ids[n_out - 3..].iter().all(|&t| t == best_id) {
                break;
            }
            out_ids.push(best_id);
            cur_token = best_id;
        }

        self.tok.decode(&out_ids)
    }
}
