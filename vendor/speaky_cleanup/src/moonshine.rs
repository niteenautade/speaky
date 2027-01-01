use crate::onnx::{dequant_u8_table, find_node_weight, parse_onnx, softmax_row, ParsedOnnxGraph, QLinear, RawTensor};
use serde_json::Value;
use std::collections::HashMap;
use std::fs;
use std::path::Path;

/// Per-checkpoint shape. Read from the ONNX weights at load time:
/// Tiny checkpoints are d_model 288 / 6 layers, Base checkpoints 416 / 8.
struct Dim {
    d_model: usize,
    n_heads: usize,
    d_kv: usize,
    rotary_dim: usize,
    n_layers: usize,
    vocab: usize,
}

impl Dim {
    fn new(d_model: usize, n_layers: usize, vocab: usize) -> Self {
        let n_heads = 8;
        let d_kv = d_model / n_heads;
        // rotary covers 32 dims for both Tiny (partial 0.9 of 36) and Base
        // (partial 0.62 of 52); the head tail stays unrotated.
        let rotary_dim = 32.min(d_kv);
        Self { d_model, n_heads, d_kv, rotary_dim, n_layers, vocab }
    }
}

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
        // Two export conventions. English Tiny ships int8 weights (dtype 3)
        // with a float offset in the zero-point tensor; the other checkpoints
        // ship uint8 weights (dtype 2) with an integer zero point.
        let zt = inits.get(&format!("{prefix}.weight_zero_point"));
        let weights: Vec<f32> = match (qt.dtype, zt) {
            (2, Some(t)) => {
                let zp = t.ints.first().copied().unwrap_or(0) as f32;
                qt.raw.iter().map(|&b| ((b as f32) - zp) * scale).collect()
            }
            (_, Some(t)) => {
                let off = t.floats.first().copied().unwrap_or(0.0);
                qt.raw.iter().map(|&b| ((b as i8) as f32) * scale + off).collect()
            }
            (_, None) => qt
                .raw
                .iter()
                .map(|&b| (if qt.dtype == 2 { b as f32 } else { (b as i8) as f32 }) * scale)
                .collect(),
        };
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

fn apply_rope(vec: &mut [f32], pos: usize, rotary_dim: usize) {
    // Interleaved pairs (2i, 2i+1) for i in 0..(rotary_dim/2); tail dims unrotated.
    for pair in 0..(rotary_dim / 2) {
        let freq = 10000.0f32.powf(-(2.0f32 * pair as f32) / rotary_dim as f32);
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
    dim: &Dim,
    attn: &EncAttn,
    q_proj: &mut [f32], // [q_len, d_model]
    q_len: usize,
    q_pos_offset: usize,
    k_proj: &[f32], // [kv_len, d_model]
    v_proj: &[f32], // [kv_len, d_model]
    kv_len: usize,
    rope_q_and_k: bool,
) -> Vec<f32> {
    let d_model = dim.d_model;
    let n_heads = dim.n_heads;
    let d_kv = dim.d_kv;
    if rope_q_and_k {
        for qi in 0..q_len {
            let pos = q_pos_offset + qi;
            for h in 0..n_heads {
                let off = qi * d_model + h * d_kv;
                apply_rope(&mut q_proj[off..off + d_kv], pos, dim.rotary_dim);
            }
        }
    }

    let inv_sqrt_d = 1.0f32 / (d_kv as f32).sqrt();
    let mut ctx = vec![0.0f32; q_len * d_model];
    for h in 0..n_heads {
        let h_off = h * d_kv;
        for qi in 0..q_len {
            let q_slice = &q_proj[qi * d_model + h_off..qi * d_model + h_off + d_kv];
            let mut scores = vec![0.0f32; kv_len];
            for kj in 0..kv_len {
                let k_slice = &k_proj[kj * d_model + h_off..kj * d_model + h_off + d_kv];
                let mut dot = 0.0f32;
                for d in 0..d_kv {
                    dot += q_slice[d] * k_slice[d];
                }
                scores[kj] = dot * inv_sqrt_d;
            }
            softmax_row(&mut scores);
            let out_slice = &mut ctx[qi * d_model + h_off..qi * d_model + h_off + d_kv];
            for kj in 0..kv_len {
                let w = scores[kj];
                if w == 0.0 {
                    continue;
                }
                let v_slice = &v_proj[kj * d_model + h_off..kj * d_model + h_off + d_kv];
                for d in 0..d_kv {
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


/// One of several possible names for the same projection. English exports
/// call the attention output "dense" and the decoder MLP up/down; the
/// non-English exports call them "o_proj" and "fc1/fc2".
///
/// The bias is resolved by trying every candidate name and keeping the one
/// that exists: a missing bias used to be swallowed silently and produced
/// fluent-looking garbage.
fn w_any<F>(
    _graph: &ParsedOnnxGraph,
    w: &F,
    pfx: &str,
    candidates: &[&str],
    bias_candidates: &[String],
) -> Result<QLinear, String>
where
    F: Fn(&str, Option<&str>) -> Result<QLinear, String>,
{
    let mut last_err = String::new();
    for sub in candidates {
        match w(sub, None) {
            Ok(mut q) => {
                if q.bias.is_none() && !bias_candidates.is_empty() {
                    let bias = find_bias(_graph, bias_candidates);
                    if bias.is_none() && !bias_candidates.iter().any(|b| b.is_empty()) {
                        return Err(format!(
                            "node {pfx}{sub} found but none of the biases {bias_candidates:?} exist"
                        ));
                    }
                    q.bias = bias;
                }
                return Ok(q);
            }
            Err(e) => last_err = e,
        }
    }
    Err(if last_err.is_empty() {
        format!("missing node {pfx} for {candidates:?}")
    } else {
        last_err
    })
}

fn find_bias(graph: &ParsedOnnxGraph, names: &[String]) -> Option<Vec<f32>> {
    names
        .iter()
        .filter(|n| !n.is_empty())
        .find_map(|n| graph.inits.get(n).map(|t| t.floats.clone()))
}

/// Input tensor name at `index` of the first node with this op and name.
fn graph_input_of(
    node_io: &[(String, String, Vec<String>)],
    op: &str,
    name: &str,
    index: usize,
) -> Option<String> {
    node_io
        .iter()
        .find(|(o, n, ins)| o == op && n == name && ins.len() > index)
        .map(|(_, _, ins)| ins[index].clone())
}

pub struct SpeakyMoonshineModel {
    dim: Dim,
    tok: BpeDecoder,
    conv1: Conv1d,
    gn_scale: Vec<f32>,
    gn_bias: Vec<f32>,
    conv2: Conv1d,
    conv3: Conv1d,
    enc_layers: Vec<EncLayer>,
    enc_final_ln: Vec<f32>,
    emb: Vec<f32>, // [vocab, d_model]
    dec_layers: Vec<DecLayer>,
    dec_final_ln: Vec<f32>,
}

impl SpeakyMoonshineModel {
    pub fn load(model_dir: &str) -> Result<Self, String> {
        let dir = Path::new(model_dir);
        let tok = BpeDecoder::from_file(&dir.join("tokenizer.json"))?;
        let enc = parse_onnx(&dir.join("encoder_model_quantized.onnx"))?;
        let dec = parse_onnx(&dir.join("decoder_model_quantized.onnx"))?;

        // Shape comes from the weights themselves: conv1 is [d_model, 1, 127],
        // the layer norm weights are [d_model], and the embedding table carries
        // [vocab, d_model]. Tiny is 288/6, Base is 416/8.
        let conv1_t = enc
            .inits
            .get("conv1.weight_quantized")
            .ok_or_else(|| "missing conv1 weights".to_string())?;
        let d_model = *conv1_t
            .dims
            .first()
            .ok_or_else(|| "conv1 has no shape".to_string())?;
        let n_layers = (0..)
            .take_while(|b| {
                enc.inits
                    .contains_key(&format!("layers.{b}.input_layernorm.weight"))
            })
            .count();
        if n_layers == 0 {
            return Err("no encoder layers".to_string());
        }
        let emb_t = dec
            .inits
            .get("model.decoder.embed_tokens.weight_quantized")
            .ok_or_else(|| "missing embed_tokens".to_string())?;
        let emb_scale = dec.inits["model.decoder.embed_tokens.weight_scale"].floats[0];
        let emb_zp = *dec.inits["model.decoder.embed_tokens.weight_zero_point"]
            .ints
            .first()
            .unwrap_or(&0) as f32;
        let vocab = emb_t.dims.first().copied().unwrap_or(0);
        if d_model == 0 || vocab == 0 {
            return Err("invalid model shape".to_string());
        }
        let dim = Dim::new(d_model, n_layers, vocab);

        let conv1 = Conv1d::from_quantized(&enc.inits, "conv1", 64)?;
        let conv2 = Conv1d::from_quantized(&enc.inits, "conv2", 3)?;
        let conv3 = Conv1d::from_quantized(&enc.inits, "conv3", 2)?;

        // GroupNorm affine: traced through the graph rather than by fixed
        // "onnx::Mul_*"/"onnx::Add_*" names, which differ per export.
        let gn_scale = graph_input_of(&enc.node_io, "Mul", "/groupnorm/Mul", 1)
            .and_then(|name| enc.inits.get(&name))
            .map(|t| t.floats.clone())
            .ok_or_else(|| "missing groupnorm scale".to_string())?;
        let gn_bias = graph_input_of(&enc.node_io, "Add", "/groupnorm/Add", 1)
            .and_then(|name| enc.inits.get(&name))
            .map(|t| t.floats.clone())
            .ok_or_else(|| "missing groupnorm bias".to_string())?;

        let mut enc_layers = Vec::with_capacity(dim.n_layers);
        for b in 0..dim.n_layers {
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
                    o: w_any(&enc, &w, &pfx, &["self_attn/dense/", "self_attn/o_proj/"], &[])?,
                },
                ln1: enc.inits[&format!("layers.{b}.post_attention_layernorm.weight")]
                    .floats
                    .clone(),
                fc1: w("mlp/fc1/", Some(&format!("layers.{b}.mlp.fc1.bias")))?,
                fc2: w("mlp/fc2/", Some(&format!("layers.{b}.mlp.fc2.bias")))?,
            });
        }
        let enc_final_ln = enc.inits["layer_norm.weight"].floats.clone();

        let emb = dequant_u8_table(emb_t, emb_scale, emb_zp);

        let mut dec_layers = Vec::with_capacity(dim.n_layers);
        for b in 0..dim.n_layers {
            let pfx = format!("/model/decoder/layers.{b}/");
            let w = |sub: &str, bias_name: Option<&str>| -> Result<QLinear, String> {
                let key = format!("{pfx}{sub}");
                let wn = find_node_weight(&dec.matmul_nodes, &key)
                    .ok_or_else(|| format!("missing decoder node {key}"))?;
                QLinear::from_weight_tensor(&dec.inits, wn, bias_name)
            };
            let up = w_any(
                &dec,
                &w,
                &pfx,
                &["mlp/up_proj/", "mlp/fc1/"],
                &[
                    format!("model.decoder.layers.{b}.mlp.up_proj.bias"),
                    format!("model.decoder.layers.{b}.mlp.fc1.bias"),
                ],
            )?;
            let down = w_any(
                &dec,
                &w,
                &pfx,
                &["mlp/down_proj/", "mlp/fc2/"],
                &[
                    format!("model.decoder.layers.{b}.mlp.down_proj.bias"),
                    format!("model.decoder.layers.{b}.mlp.fc2.bias"),
                ],
            )?;
            dec_layers.push(DecLayer {
                ln0: dec.inits[&format!("model.decoder.layers.{b}.input_layernorm.weight")]
                    .floats
                    .clone(),
                self_attn: EncAttn {
                    q: w("self_attn/q_proj/", None)?,
                    k: w("self_attn/k_proj/", None)?,
                    v: w("self_attn/v_proj/", None)?,
                    o: w_any(&dec, &w, &pfx, &["self_attn/dense/", "self_attn/o_proj/"], &[])?,
                },
                ln1: dec.inits[&format!("model.decoder.layers.{b}.post_attention_layernorm.weight")]
                    .floats
                    .clone(),
                cross_attn: EncAttn {
                    q: w("encoder_attn/q_proj/", None)?,
                    k: w("encoder_attn/k_proj/", None)?,
                    v: w("encoder_attn/v_proj/", None)?,
                    o: w_any(&dec, &w, &pfx, &["encoder_attn/dense/", "encoder_attn/o_proj/"], &[])?,
                },
                ln2: dec.inits[&format!("model.decoder.layers.{b}.final_layernorm.weight")]
                    .floats
                    .clone(),
                up_proj: up,
                down_proj: down,
            });
        }
        let dec_final_ln = dec.inits["model.decoder.norm.weight"].floats.clone();

        Ok(Self {
            dim,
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
        self.transcribe_with_beam(samples, 1)
    }

    /// beam == 1 is greedy (the old behaviour). beam > 1 keeps that many
    /// hypotheses alive and picks the best-scoring finished one.
    pub fn transcribe_with_beam(&self, samples: &[f32], beam: usize) -> String {
        let dim = &self.dim;
        let d_model = dim.d_model;
        let n_heads = dim.n_heads;
        let d_kv = dim.d_kv;
        let n_layers = dim.n_layers;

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

        // GroupNorm(num_groups=1, num_channels=d_model)
        let n_elem = c1.len() as f32;
        let mean = c1.iter().sum::<f32>() / n_elem;
        let var = c1.iter().map(|&v| (v - mean) * (v - mean)).sum::<f32>() / n_elem;
        let inv_std = 1.0f32 / (var + 1e-5f32).sqrt();
        for ch in 0..d_model {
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

        // Transpose [d_model, l3] -> [l3, d_model]
        let slen = l3;
        let mut h = vec![0.0f32; slen * d_model];
        for ch in 0..d_model {
            for t in 0..slen {
                h[t * d_model + ch] = c3[ch * slen + t];
            }
        }

        for layer in &self.enc_layers {
            let n0 = layer_norm(&h, slen, d_model, &layer.ln0);
            let mut q = layer.attn.q.forward(&n0, slen);
            let mut k = layer.attn.k.forward(&n0, slen);
            let v = layer.attn.v.forward(&n0, slen);
            for kj in 0..slen {
                for hd in 0..n_heads {
                    let off = kj * d_model + hd * d_kv;
                    apply_rope(&mut k[off..off + d_kv], kj, dim.rotary_dim);
                }
            }
            let a = run_attn(dim, &layer.attn, &mut q, slen, 0, &k, &v, slen, true);
            for i in 0..h.len() {
                h[i] += a[i];
            }

            let n1 = layer_norm(&h, slen, d_model, &layer.ln1);
            let mut f = layer.fc1.forward(&n1, slen);
            for val in &mut f {
                *val = gelu_erf(*val);
            }
            let o = layer.fc2.forward(&f, slen);
            for i in 0..h.len() {
                h[i] += o[i];
            }
        }
        let enc_out = layer_norm(&h, slen, d_model, &self.enc_final_ln);

        // Precompute cross-attention K and V for every decoder layer.
        let mut cross_kv: Vec<(Vec<f32>, Vec<f32>)> = Vec::with_capacity(n_layers);
        for layer in &self.dec_layers {
            let ck = layer.cross_attn.k.forward(&enc_out, slen);
            let cv = layer.cross_attn.v.forward(&enc_out, slen);
            cross_kv.push((ck, cv));
        }

        // Cap tokens proportional to audio length (~6 tokens/sec * safety factor)
        // to prevent runaway repetition.
        let max_steps = ((audio.len() as f32 / 16000.0) * 12.0 + 16.0).clamp(16.0, 256.0) as usize;

        let beam_width = beam.max(1);
        if beam_width == 1 {
            let mut out_ids: Vec<u32> = Vec::with_capacity(max_steps);
            let mut cur_token = 1u32;
            let mut k_cache: Vec<Vec<f32>> = (0..n_layers).map(|_| Vec::new()).collect();
            let mut v_cache: Vec<Vec<f32>> = (0..n_layers).map(|_| Vec::new()).collect();
            for step in 0..max_steps {
                let logits = self.decoder_step(cur_token, step, &cross_kv, &mut k_cache, &mut v_cache, slen);
                let next = argmax_token(&logits);
                if next == 2 {
                    break;
                }
                let n_out = out_ids.len();
                if n_out >= 3 && out_ids[n_out - 3..].iter().all(|&t| t == next) {
                    break;
                }
                out_ids.push(next);
                cur_token = next;
            }
            return self.tok.decode(&out_ids);
        }

        // Beam search: each hypothesis carries its own self-attention cache and
        // running score; finished ones are kept aside and the best wins.
        struct Hyp {
            ids: Vec<u32>,
            score: f32,
            last: u32,
            k: Vec<Vec<f32>>,
            v: Vec<Vec<f32>>,
            done: bool,
        }
        let mut hyps: Vec<Hyp> = vec![Hyp {
            ids: Vec::new(),
            score: 0.0,
            last: 1,
            k: (0..n_layers).map(|_| Vec::new()).collect(),
            v: (0..n_layers).map(|_| Vec::new()).collect(),
            done: false,
        }];
        let mut finished: Vec<Hyp> = Vec::new();

        for step in 0..max_steps {
            // One forward pass per live hypothesis; keep the cache it produced
            // so children inherit it without recomputing.
            struct Scored {
                tok: u32,
                score: f32,
                k: Vec<Vec<f32>>,
                v: Vec<Vec<f32>>,
                parent: usize,
            }
            let mut candidates: Vec<Scored> = Vec::new();
            for (hi, h) in hyps.iter().enumerate() {
                if h.done {
                    continue;
                }
                let mut k = h.k.clone();
                let mut v = h.v.clone();
                let logits = self.decoder_step(h.last, step, &cross_kv, &mut k, &mut v, slen);
                for (tok, lp) in top_k_tokens(&logits, beam_width) {
                    candidates.push(Scored { tok, score: h.score + lp, k: k.clone(), v: v.clone(), parent: hi });
                }
            }
            candidates.sort_by(|a, b| b.score.partial_cmp(&a.score).unwrap_or(std::cmp::Ordering::Equal));
            candidates.truncate(beam_width);

            let mut next_hyps: Vec<Hyp> = Vec::new();
            for c in candidates {
                let parent = &hyps[c.parent];
                let mut ids = parent.ids.clone();
                let mut h = Hyp { ids: Vec::new(), score: c.score, last: c.tok, k: c.k, v: c.v, done: false };
                let tok = c.tok;
                if tok == 2 {
                    h.ids = ids;
                    h.done = true;
                    finished.push(h);
                    continue;
                }
                ids.push(tok);
                let n = ids.len();
                if n >= 3 && ids[n - 3..].iter().all(|&t| t == tok) {
                    h.ids = ids;
                    h.done = true;
                    finished.push(h);
                    continue;
                }
                h.ids = ids;
                next_hyps.push(h);
            }
            if next_hyps.is_empty() {
                break;
            }
            hyps = next_hyps;
        }
        hyps.extend(finished);
        hyps.sort_by(|a, b| {
            let sa = a.score / (a.ids.len() as f32 + 1.0);
            let sb = b.score / (b.ids.len() as f32 + 1.0);
            sb.partial_cmp(&sa).unwrap_or(std::cmp::Ordering::Equal)
        });
        match hyps.first() {
            Some(best) => self.tok.decode(&best.ids),
            None => String::new(),
        }
    }

    /// Runs the decoder for one step and returns the logits over the vocabulary.
    fn decoder_step(
        &self,
        cur_token: u32,
        step: usize,
        cross_kv: &[(Vec<f32>, Vec<f32>)],
        self_k_cache: &mut [Vec<f32>],
        self_v_cache: &mut [Vec<f32>],
        slen: usize,
    ) -> Vec<f32> {
        let dim = &self.dim;
        let d_model = dim.d_model;
        let n_heads = dim.n_heads;
        let d_kv = dim.d_kv;

        let idx = (cur_token as usize) * d_model;
        let mut dh = vec![0.0f32; d_model];
        if idx + d_model <= self.emb.len() {
            dh.copy_from_slice(&self.emb[idx..idx + d_model]);
        }

        for (bi, layer) in self.dec_layers.iter().enumerate() {
            let n0 = layer_norm(&dh, 1, d_model, &layer.ln0);
            let mut q = layer.self_attn.q.forward(&n0, 1);
            let mut k_new = layer.self_attn.k.forward(&n0, 1);
            let v_new = layer.self_attn.v.forward(&n0, 1);
            for hd in 0..n_heads {
                let off = hd * d_kv;
                apply_rope(&mut k_new[off..off + d_kv], step, dim.rotary_dim);
            }
            self_k_cache[bi].extend_from_slice(&k_new);
            self_v_cache[bi].extend_from_slice(&v_new);
            let sa = run_attn(
                dim,
                &layer.self_attn,
                &mut q,
                1,
                step,
                &self_k_cache[bi],
                &self_v_cache[bi],
                step + 1,
                true,
            );
            for i in 0..d_model {
                dh[i] += sa[i];
            }

            let n1 = layer_norm(&dh, 1, d_model, &layer.ln1);
            let mut cq = layer.cross_attn.q.forward(&n1, 1);
            let ca = run_attn(
                dim,
                &layer.cross_attn,
                &mut cq,
                1,
                step,
                &cross_kv[bi].0,
                &cross_kv[bi].1,
                slen,
                false,
            );
            for i in 0..d_model {
                dh[i] += ca[i];
            }

            let n2 = layer_norm(&dh, 1, d_model, &layer.ln2);
            let up = layer.up_proj.forward(&n2, 1);
            let half = up.len() / 2;
            let mut gated = Vec::with_capacity(half);
            for i in 0..half {
                gated.push(up[i] * silu(up[half + i]));
            }
            let o = layer.down_proj.forward(&gated, 1);
            for i in 0..d_model {
                dh[i] += o[i];
            }
        }

        let dnorm = layer_norm(&dh, 1, d_model, &self.dec_final_ln);
        let mut logits = vec![f32::NEG_INFINITY; dim.vocab];
        for vid in 0..dim.vocab {
            let erow = &self.emb[vid * d_model..(vid + 1) * d_model];
            let mut dot = 0.0f32;
            for d in 0..d_model {
                dot += dnorm[d] * erow[d];
            }
            logits[vid] = dot;
        }
        logits
    }
}

fn argmax_token(logits: &[f32]) -> u32 {
    let mut best = 2u32;
    let mut best_score = f32::NEG_INFINITY;
    for (i, &v) in logits.iter().enumerate() {
        if v > best_score {
            best_score = v;
            best = i as u32;
        }
    }
    best
}

/// Top-n tokens by logit, converted to log-probabilities for beam scoring.
fn top_k_tokens(logits: &[f32], k: usize) -> Vec<(u32, f32)> {
    let mut it: Vec<(usize, f32)> = logits.iter().map(|&v| (0, v)).collect();
    for (i, slot) in it.iter_mut().enumerate() {
        *slot = (i, logits[i]);
    }
    let max = logits.iter().copied().fold(f32::NEG_INFINITY, f32::max);
    let mut sum = 0.0f32;
    for &v in logits {
        sum += (v - max).exp();
    }
    let log_norm = sum.ln();
    let mut scored: Vec<(u32, f32)> = it
        .iter()
        .map(|&(i, v)| (i as u32, v - max - log_norm))
        .collect();
    scored.sort_by(|a, b| b.1.partial_cmp(&a.1).unwrap_or(std::cmp::Ordering::Equal));
    scored.truncate(k);
    scored
}
