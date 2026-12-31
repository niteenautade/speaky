use crate::onnx::{
    dequant_u8_table, find_node_weight, find_tensor_by_suffix, parse_onnx, softmax_row, QLinear,
    RawTensor,
};
use serde_json::Value;
use std::collections::HashMap;
use std::fs;
use std::path::Path;

fn sorted_matmul_names(inits: &HashMap<String, RawTensor>) -> Vec<String> {
    let mut pairs: Vec<(u32, String)> = inits
        .keys()
        .filter_map(|k| {
            k.strip_prefix("onnx::MatMul_")
                .and_then(|rest| rest.strip_suffix("_quantized"))
                .and_then(|num| num.parse::<u32>().ok().map(|id| (id, k.clone())))
        })
        .collect();
    pairs.sort_by_key(|p| p.0);
    pairs.into_iter().map(|p| p.1).collect()
}

fn rms_norm(x: &[f32], m: usize, d_model: usize, w: &[f32]) -> Vec<f32> {
    let mut out = vec![0.0f32; m * d_model];
    for r in 0..m {
        let xr = &x[r * d_model..(r + 1) * d_model];
        let or = &mut out[r * d_model..(r + 1) * d_model];
        let mut ss = 0.0f32;
        for &v in xr {
            ss += v * v;
        }
        let inv = 1.0f32 / ((ss / d_model as f32) + 1e-6f32).sqrt();
        for i in 0..d_model {
            or[i] = xr[i] * inv * w[i];
        }
    }
    out
}

fn gelu_new(x: f32) -> f32 {
    let c = 0.7978845608f32;
    let inner = c * (x + 0.044715f32 * x * x * x);
    0.5f32 * x * (1.0f32 + inner.tanh())
}

fn rel_pos_bucket(rel_pos: i32, bidirectional: bool) -> usize {
    let mut num_buckets = 32i32;
    let max_distance = 128i32;
    let mut rel_buckets = 0i32;
    let mut rp = rel_pos;
    if bidirectional {
        num_buckets /= 2;
        if rp > 0 {
            rel_buckets += num_buckets;
        }
        rp = rp.abs();
    } else {
        rp = (-rp).max(0);
    }
    let max_exact = num_buckets / 2;
    let val = if rp < max_exact {
        rp
    } else {
        let large = max_exact as f32
            + ((rp as f32 / max_exact as f32).ln()
                / (max_distance as f32 / max_exact as f32).ln())
                * (num_buckets - max_exact) as f32;
        (large as i32).min(num_buckets - 1)
    };
    (rel_buckets + val) as usize
}

struct BlockAttn {
    q: QLinear,
    k: QLinear,
    v: QLinear,
    o: QLinear,
}

enum FfnLayer {
    Relu { wi: QLinear, wo: QLinear },
    GatedGelu { wi_0: QLinear, wi_1: QLinear, wo: QLinear },
}

impl FfnLayer {
    fn forward(&self, x: &[f32], m: usize) -> Vec<f32> {
        match self {
            FfnLayer::Relu { wi, wo } => {
                let mut f = wi.forward(x, m);
                for val in &mut f {
                    if *val < 0.0 {
                        *val = 0.0;
                    }
                }
                wo.forward(&f, m)
            }
            FfnLayer::GatedGelu { wi_0, wi_1, wo } => {
                let a = wi_0.forward(x, m);
                let b = wi_1.forward(x, m);
                let mut f = Vec::with_capacity(a.len());
                for i in 0..a.len() {
                    f.push(gelu_new(a[i]) * b[i]);
                }
                wo.forward(&f, m)
            }
        }
    }
}

struct EncBlock {
    ln0: Vec<f32>,
    attn: BlockAttn,
    ln1: Vec<f32>,
    ffn: FfnLayer,
}

struct DecBlock {
    ln0: Vec<f32>,
    self_attn: BlockAttn,
    ln1: Vec<f32>,
    cross_attn: BlockAttn,
    ln2: Vec<f32>,
    ffn: FfnLayer,
}

fn run_attn_qkv(
    attn: &BlockAttn,
    q: &[f32],
    q_len: usize,
    q_pos_offset: usize,
    k: &[f32],
    v: &[f32],
    kv_len: usize,
    n_heads: usize,
    d_kv: usize,
    rel_bias: Option<&[f32]>,
    bidirectional: bool,
) -> Vec<f32> {
    let inner_dim = n_heads * d_kv;
    let mut ctx = vec![0.0f32; q_len * inner_dim];
    for h in 0..n_heads {
        let h_off = h * d_kv;
        for qi in 0..q_len {
            let abs_q = q_pos_offset + qi;
            let mut scores = vec![0.0f32; kv_len];
            for kj in 0..kv_len {
                let mut dot = 0.0f32;
                let q_slice = &q[qi * inner_dim + h_off..qi * inner_dim + h_off + d_kv];
                let k_slice = &k[kj * inner_dim + h_off..kj * inner_dim + h_off + d_kv];
                for d in 0..d_kv {
                    dot += q_slice[d] * k_slice[d];
                }
                if let Some(rb) = rel_bias {
                    let b = rel_pos_bucket(kj as i32 - abs_q as i32, bidirectional);
                    dot += rb[b * n_heads + h];
                }
                scores[kj] = dot;
            }
            softmax_row(&mut scores);
            let out_slice = &mut ctx[qi * inner_dim + h_off..qi * inner_dim + h_off + d_kv];
            for kj in 0..kv_len {
                let w = scores[kj];
                if w == 0.0 {
                    continue;
                }
                let v_slice = &v[kj * inner_dim + h_off..kj * inner_dim + h_off + d_kv];
                for d in 0..d_kv {
                    out_slice[d] += w * v_slice[d];
                }
            }
        }
    }
    attn.o.forward(&ctx, q_len)
}

struct UnigramTokenizer {
    vocab: Vec<(String, f32)>,
    piece_to_id: HashMap<String, u32>,
    unk_id: u32,
}

impl UnigramTokenizer {
    fn from_file(path: &Path) -> Result<Self, String> {
        let s = fs::read_to_string(path).map_err(|e| format!("read tokenizer: {e}"))?;
        let v: Value = serde_json::from_str(&s).map_err(|e| format!("parse tokenizer: {e}"))?;
        let arr = v["model"]["vocab"]
            .as_array()
            .ok_or_else(|| "missing tokenizer vocab".to_string())?;
        let unk_id = v["model"]["unk_id"].as_u64().unwrap_or(2) as u32;
        let mut vocab = Vec::with_capacity(arr.len());
        let mut piece_to_id = HashMap::with_capacity(arr.len());
        for (i, item) in arr.iter().enumerate() {
            let p = item[0].as_str().unwrap_or("").to_string();
            let sc = item[1].as_f64().unwrap_or(0.0) as f32;
            piece_to_id.insert(p.clone(), i as u32);
            vocab.push((p, sc));
        }
        Ok(Self {
            vocab,
            piece_to_id,
            unk_id,
        })
    }

    fn encode(&self, text: &str) -> Vec<u32> {
        let collapsed: String = text.split_whitespace().collect::<Vec<_>>().join(" ");
        if collapsed.is_empty() {
            return vec![1];
        }
        let norm = format!("▁{}", collapsed.replace(' ', "▁"));
        let chars: Vec<(usize, usize)> = norm
            .char_indices()
            .map(|(i, c)| (i, i + c.len_utf8()))
            .collect();
        let n = chars.len();
        let mut best_score = vec![f32::NEG_INFINITY; n + 1];
        let mut best_prev = vec![(0usize, self.unk_id); n + 1];
        best_score[0] = 0.0;

        for start in 0..n {
            if best_score[start] == f32::NEG_INFINITY {
                continue;
            }
            let b_start = chars[start].0;
            let mut matched_any = false;
            let max_end = (start + 32).min(n);
            for end in (start + 1)..=max_end {
                let b_end = chars[end - 1].1;
                let sub = &norm[b_start..b_end];
                if let Some(&id) = self.piece_to_id.get(sub) {
                    matched_any = true;
                    let cand = best_score[start] + self.vocab[id as usize].1;
                    if cand > best_score[end] {
                        best_score[end] = cand;
                        best_prev[end] = (start, id);
                    }
                }
            }
            if !matched_any || best_score[start + 1] == f32::NEG_INFINITY {
                let cand = best_score[start] - 20.0;
                if cand > best_score[start + 1] {
                    best_score[start + 1] = cand;
                    best_prev[start + 1] = (start, self.unk_id);
                }
            }
        }
        let mut ids = Vec::new();
        let mut pos = n;
        while pos > 0 {
            let (prev, id) = best_prev[pos];
            ids.push(id);
            pos = prev;
        }
        ids.reverse();
        ids.push(1); // </s>
        ids
    }

    fn decode(&self, ids: &[u32]) -> String {
        let mut raw = String::new();
        for &id in ids {
            if id <= 2 {
                continue;
            }
            if let Some((p, _)) = self.vocab.get(id as usize) {
                raw.push_str(p);
            }
        }
        raw.replace('▁', " ").trim().to_string()
    }
}

pub struct SpeakyT5Model {
    d_model: usize,
    n_heads: usize,
    d_kv: usize,
    prompt_prefix: &'static str,
    tok: UnigramTokenizer,
    emb: Vec<f32>,
    enc_rb: Vec<f32>,
    dec_rb: Vec<f32>,
    enc_blocks: Vec<EncBlock>,
    enc_final_ln: Vec<f32>,
    dec_blocks: Vec<DecBlock>,
    dec_final_ln: Vec<f32>,
    lm_head: QLinear,
}

impl SpeakyT5Model {
    pub fn load(model_dir: &str) -> Result<Self, String> {
        let dir = Path::new(model_dir);
        let tok = UnigramTokenizer::from_file(&dir.join("tokenizer.json"))?;

        let enc_path = if dir.join("encoder_model_quant.onnx").exists() {
            dir.join("encoder_model_quant.onnx")
        } else {
            dir.join("encoder_model_quantized.onnx")
        };
        let dec_path = if dir.join("init_decoder_quant.onnx").exists() {
            dir.join("init_decoder_quant.onnx")
        } else if dir.join("decoder_model_merged_quantized.onnx").exists() {
            dir.join("decoder_model_merged_quantized.onnx")
        } else {
            dir.join("init_decoder_model_quantized.onnx")
        };

        let enc = parse_onnx(&enc_path)?;
        let dec = parse_onnx(&dec_path)?;

        let emb_t = find_tensor_by_suffix(&enc.inits, &[
            "encoder.embed_tokens.weight_quantized",
            "embed_tokens.weight_quantized",
        ])
        .ok_or_else(|| "missing embed_tokens".to_string())?;
        let emb_scale = find_tensor_by_suffix(&enc.inits, &[
            "encoder.embed_tokens.weight_scale",
            "embed_tokens.weight_scale",
        ])
        .ok_or_else(|| "missing embed_tokens scale".to_string())?
        .floats[0];
        let emb_zp = find_tensor_by_suffix(&enc.inits, &[
            "encoder.embed_tokens.weight_zero_point",
            "embed_tokens.weight_zero_point",
        ])
        .and_then(|t| t.ints.first().copied())
        .unwrap_or(0) as f32;
        let emb = dequant_u8_table(emb_t, emb_scale, emb_zp);

        let enc_rb_t = find_tensor_by_suffix(&enc.inits, &[
            "encoder.block.0.layer.0.SelfAttention.relative_attention_bias.weight_quantized",
            "block.0.layer.0.SelfAttention.relative_attention_bias.weight_quantized",
        ])
        .ok_or_else(|| "missing enc relative_attention_bias".to_string())?;
        let enc_rb_scale = find_tensor_by_suffix(&enc.inits, &[
            "encoder.block.0.layer.0.SelfAttention.relative_attention_bias.weight_scale",
            "block.0.layer.0.SelfAttention.relative_attention_bias.weight_scale",
        ])
        .unwrap()
        .floats[0];
        let enc_rb_zp = find_tensor_by_suffix(&enc.inits, &[
            "encoder.block.0.layer.0.SelfAttention.relative_attention_bias.weight_zero_point",
            "block.0.layer.0.SelfAttention.relative_attention_bias.weight_zero_point",
        ])
        .and_then(|t| t.ints.first().copied())
        .unwrap_or(0) as f32;
        let enc_rb = dequant_u8_table(enc_rb_t, enc_rb_scale, enc_rb_zp);

        let dec_rb_t = find_tensor_by_suffix(&dec.inits, &[
            "decoder.block.0.layer.0.SelfAttention.relative_attention_bias.weight_quantized",
            "decoder.block.0.layer.0.SelfAttention.relative_attention_bias.weight_merged_0_quantized",
        ])
        .ok_or_else(|| "missing dec relative_attention_bias".to_string())?;
        let dec_rb_scale = find_tensor_by_suffix(&dec.inits, &[
            "decoder.block.0.layer.0.SelfAttention.relative_attention_bias.weight_scale",
            "decoder.block.0.layer.0.SelfAttention.relative_attention_bias.weight_merged_0_scale",
        ])
        .unwrap()
        .floats[0];
        let dec_rb_zp = find_tensor_by_suffix(&dec.inits, &[
            "decoder.block.0.layer.0.SelfAttention.relative_attention_bias.weight_zero_point",
            "decoder.block.0.layer.0.SelfAttention.relative_attention_bias.weight_merged_0_zero_point",
        ])
        .and_then(|t| t.ints.first().copied())
        .unwrap_or(0) as f32;
        let dec_rb = dequant_u8_table(dec_rb_t, dec_rb_scale, dec_rb_zp);

        let enc_final_ln = find_tensor_by_suffix(&enc.inits, &[
            "encoder.final_layer_norm.weight",
            "final_layer_norm.weight",
        ])
        .ok_or_else(|| "missing encoder final_layer_norm".to_string())?
        .floats
        .clone();

        let dec_final_ln = find_tensor_by_suffix(&dec.inits, &[
            "decoder.final_layer_norm.weight",
            "decoder.final_layer_norm.weight_merged_0",
        ])
        .ok_or_else(|| "missing decoder final_layer_norm".to_string())?
        .floats
        .clone();

        let d_model = enc_final_ln.len();
        let n_heads = enc_rb_t.dims.get(1).copied().unwrap_or(4);

        let mut n_layers = 0usize;
        while find_tensor_by_suffix(&enc.inits, &[
            &format!("encoder.block.{n_layers}.layer.0.layer_norm.weight"),
            &format!("block.{n_layers}.layer.0.layer_norm.weight"),
        ])
        .is_some()
        {
            n_layers += 1;
        }
        if n_layers == 0 {
            return Err("no T5 encoder blocks found".to_string());
        }

        let is_named_coedit = find_node_weight(&enc.matmul_nodes, "DenseReluDense/wi_0/").is_some();

        let mut enc_blocks = Vec::with_capacity(n_layers);
        let mut dec_blocks = Vec::with_capacity(n_layers);
        let lm_head: QLinear;

        if is_named_coedit {
            for b in 0..n_layers {
                let ln0 = find_tensor_by_suffix(&enc.inits, &[
                    &format!("encoder.block.{b}.layer.0.layer_norm.weight"),
                    &format!("block.{b}.layer.0.layer_norm.weight"),
                ])
                .unwrap()
                .floats
                .clone();
                let ln1 = find_tensor_by_suffix(&enc.inits, &[
                    &format!("encoder.block.{b}.layer.1.layer_norm.weight"),
                    &format!("block.{b}.layer.1.layer_norm.weight"),
                ])
                .unwrap()
                .floats
                .clone();
                let pfx = format!("block.{b}/");
                let w = |sub: &str| -> Result<QLinear, String> {
                    let key = format!("{pfx}{sub}");
                    let wn = find_node_weight(&enc.matmul_nodes, &key)
                        .ok_or_else(|| format!("missing encoder node {key}"))?;
                    QLinear::from_weight_tensor(&enc.inits, wn, None)
                };
                enc_blocks.push(EncBlock {
                    ln0,
                    attn: BlockAttn {
                        q: w("layer.0/SelfAttention/q/")?,
                        k: w("layer.0/SelfAttention/k/")?,
                        v: w("layer.0/SelfAttention/v/")?,
                        o: w("layer.0/SelfAttention/o/")?,
                    },
                    ln1,
                    ffn: FfnLayer::GatedGelu {
                        wi_0: w("layer.1/DenseReluDense/wi_0/")?,
                        wi_1: w("layer.1/DenseReluDense/wi_1/")?,
                        wo: w("layer.1/DenseReluDense/wo/")?,
                    },
                });
            }

            for b in 0..n_layers {
                let ln0 = find_tensor_by_suffix(&dec.inits, &[
                    &format!("decoder.block.{b}.layer.0.layer_norm.weight_merged_0"),
                    &format!("decoder.block.{b}.layer.0.layer_norm.weight"),
                ])
                .unwrap()
                .floats
                .clone();
                let ln1 = find_tensor_by_suffix(&dec.inits, &[
                    &format!("decoder.block.{b}.layer.1.layer_norm.weight_merged_0"),
                    &format!("decoder.block.{b}.layer.1.layer_norm.weight"),
                ])
                .unwrap()
                .floats
                .clone();
                let ln2 = find_tensor_by_suffix(&dec.inits, &[
                    &format!("decoder.block.{b}.layer.2.layer_norm.weight_merged_0"),
                    &format!("decoder.block.{b}.layer.2.layer_norm.weight"),
                ])
                .unwrap()
                .floats
                .clone();
                let pfx = format!("decoder/block.{b}/");
                let w = |sub: &str| -> Result<QLinear, String> {
                    let key = format!("{pfx}{sub}");
                    let wn = find_node_weight(&dec.matmul_nodes, &key)
                        .ok_or_else(|| format!("missing decoder node {key}"))?;
                    QLinear::from_weight_tensor(&dec.inits, wn, None)
                };
                dec_blocks.push(DecBlock {
                    ln0,
                    self_attn: BlockAttn {
                        q: w("layer.0/SelfAttention/q/")?,
                        k: w("layer.0/SelfAttention/k/")?,
                        v: w("layer.0/SelfAttention/v/")?,
                        o: w("layer.0/SelfAttention/o/")?,
                    },
                    ln1,
                    cross_attn: BlockAttn {
                        q: w("layer.1/EncDecAttention/q/")?,
                        k: w("layer.1/EncDecAttention/k/")?,
                        v: w("layer.1/EncDecAttention/v/")?,
                        o: w("layer.1/EncDecAttention/o/")?,
                    },
                    ln2,
                    ffn: FfnLayer::GatedGelu {
                        wi_0: w("layer.2/DenseReluDense/wi_0/")?,
                        wi_1: w("layer.2/DenseReluDense/wi_1/")?,
                        wo: w("layer.2/DenseReluDense/wo/")?,
                    },
                });
            }
            let lm_w = find_node_weight(&dec.matmul_nodes, "/lm_head/")
                .ok_or_else(|| "missing /lm_head/ node".to_string())?;
            lm_head = QLinear::from_weight_tensor(&dec.inits, lm_w, None)?;
        } else {
            let enc_mm = sorted_matmul_names(&enc.inits);
            if enc_mm.len() != n_layers * 6 {
                return Err(format!("unexpected encoder layers count: {}", enc_mm.len()));
            }
            for b in 0..n_layers {
                let base = b * 6;
                enc_blocks.push(EncBlock {
                    ln0: enc.inits[&format!("encoder.block.{b}.layer.0.layer_norm.weight")]
                        .floats
                        .clone(),
                    attn: BlockAttn {
                        q: QLinear::from_weight_tensor(&enc.inits, &enc_mm[base], None)?,
                        k: QLinear::from_weight_tensor(&enc.inits, &enc_mm[base + 1], None)?,
                        v: QLinear::from_weight_tensor(&enc.inits, &enc_mm[base + 2], None)?,
                        o: QLinear::from_weight_tensor(&enc.inits, &enc_mm[base + 3], None)?,
                    },
                    ln1: enc.inits[&format!("encoder.block.{b}.layer.1.layer_norm.weight")]
                        .floats
                        .clone(),
                    ffn: FfnLayer::Relu {
                        wi: QLinear::from_weight_tensor(&enc.inits, &enc_mm[base + 4], None)?,
                        wo: QLinear::from_weight_tensor(&enc.inits, &enc_mm[base + 5], None)?,
                    },
                });
            }

            let dec_mm = sorted_matmul_names(&dec.inits);
            if dec_mm.len() != n_layers * 10 + 1 {
                return Err(format!("unexpected decoder layers count: {}", dec_mm.len()));
            }
            for b in 0..n_layers {
                let base = b * 10;
                dec_blocks.push(DecBlock {
                    ln0: dec.inits[&format!("decoder.block.{b}.layer.0.layer_norm.weight")]
                        .floats
                        .clone(),
                    self_attn: BlockAttn {
                        q: QLinear::from_weight_tensor(&dec.inits, &dec_mm[base], None)?,
                        k: QLinear::from_weight_tensor(&dec.inits, &dec_mm[base + 1], None)?,
                        v: QLinear::from_weight_tensor(&dec.inits, &dec_mm[base + 2], None)?,
                        o: QLinear::from_weight_tensor(&dec.inits, &dec_mm[base + 3], None)?,
                    },
                    ln1: dec.inits[&format!("decoder.block.{b}.layer.1.layer_norm.weight")]
                        .floats
                        .clone(),
                    cross_attn: BlockAttn {
                        q: QLinear::from_weight_tensor(&dec.inits, &dec_mm[base + 4], None)?,
                        k: QLinear::from_weight_tensor(&dec.inits, &dec_mm[base + 5], None)?,
                        v: QLinear::from_weight_tensor(&dec.inits, &dec_mm[base + 6], None)?,
                        o: QLinear::from_weight_tensor(&dec.inits, &dec_mm[base + 7], None)?,
                    },
                    ln2: dec.inits[&format!("decoder.block.{b}.layer.2.layer_norm.weight")]
                        .floats
                        .clone(),
                    ffn: FfnLayer::Relu {
                        wi: QLinear::from_weight_tensor(&dec.inits, &dec_mm[base + 8], None)?,
                        wo: QLinear::from_weight_tensor(&dec.inits, &dec_mm[base + 9], None)?,
                    },
                });
            }
            lm_head = QLinear::from_weight_tensor(&dec.inits, &dec_mm[n_layers * 10], None)?;
        }

        let inner_dim = enc_blocks[0].attn.q.n;
        let d_kv = inner_dim / n_heads;
        let prompt_prefix = if is_named_coedit {
            "Fix grammatical errors in this sentence: "
        } else {
            ""
        };

        Ok(Self {
            d_model,
            n_heads,
            d_kv,
            prompt_prefix,
            tok,
            emb,
            enc_rb,
            dec_rb,
            enc_blocks,
            enc_final_ln,
            dec_blocks,
            dec_final_ln,
            lm_head,
        })
    }

    fn run_chunk(&self, chunk: &str) -> String {
        let prompt = if self.prompt_prefix.is_empty() {
            chunk.to_string()
        } else {
            format!("{}{}", self.prompt_prefix, chunk)
        };
        let ids = self.tok.encode(&prompt);
        let slen = ids.len();
        if slen <= 1 || slen > 256 {
            return chunk.to_string();
        }

        let d_model = self.d_model;
        let n_layers = self.dec_blocks.len();

        let mut h = vec![0.0f32; slen * d_model];
        for (i, &id) in ids.iter().enumerate() {
            let idx = (id as usize) * d_model;
            if idx + d_model <= self.emb.len() {
                h[i * d_model..(i + 1) * d_model].copy_from_slice(&self.emb[idx..idx + d_model]);
            }
        }
        for b in &self.enc_blocks {
            let n0 = rms_norm(&h, slen, d_model, &b.ln0);
            let q = b.attn.q.forward(&n0, slen);
            let k = b.attn.k.forward(&n0, slen);
            let v = b.attn.v.forward(&n0, slen);
            let a = run_attn_qkv(&b.attn, &q, slen, 0, &k, &v, slen, self.n_heads, self.d_kv, Some(&self.enc_rb), true);
            for i in 0..h.len() {
                h[i] += a[i];
            }
            let n1 = rms_norm(&h, slen, d_model, &b.ln1);
            let o = b.ffn.forward(&n1, slen);
            for i in 0..h.len() {
                h[i] += o[i];
            }
        }
        let enc_out = rms_norm(&h, slen, d_model, &self.enc_final_ln);

        let mut cross_kv: Vec<(Vec<f32>, Vec<f32>)> = Vec::with_capacity(n_layers);
        for b in &self.dec_blocks {
            let ck = b.cross_attn.k.forward(&enc_out, slen);
            let cv = b.cross_attn.v.forward(&enc_out, slen);
            cross_kv.push((ck, cv));
        }

        let mut self_k_cache: Vec<Vec<f32>> = (0..n_layers).map(|_| Vec::new()).collect();
        let mut self_v_cache: Vec<Vec<f32>> = (0..n_layers).map(|_| Vec::new()).collect();

        let max_steps = (slen * 2 + 12).min(128);
        let mut out_ids = Vec::with_capacity(max_steps);
        let mut cur_token = 0u32;

        for step in 0..max_steps {
            let idx = (cur_token as usize) * d_model;
            let mut dh = vec![0.0f32; d_model];
            if idx + d_model <= self.emb.len() {
                dh.copy_from_slice(&self.emb[idx..idx + d_model]);
            }

            for (bi, b) in self.dec_blocks.iter().enumerate() {
                let n0 = rms_norm(&dh, 1, d_model, &b.ln0);
                let q = b.self_attn.q.forward(&n0, 1);
                let k_new = b.self_attn.k.forward(&n0, 1);
                let v_new = b.self_attn.v.forward(&n0, 1);
                self_k_cache[bi].extend_from_slice(&k_new);
                self_v_cache[bi].extend_from_slice(&v_new);
                let sa = run_attn_qkv(
                    &b.self_attn,
                    &q,
                    1,
                    step,
                    &self_k_cache[bi],
                    &self_v_cache[bi],
                    step + 1,
                    self.n_heads,
                    self.d_kv,
                    Some(&self.dec_rb),
                    false,
                );
                for i in 0..d_model {
                    dh[i] += sa[i];
                }

                let n1 = rms_norm(&dh, 1, d_model, &b.ln1);
                let cq = b.cross_attn.q.forward(&n1, 1);
                let ca = run_attn_qkv(
                    &b.cross_attn,
                    &cq,
                    1,
                    step,
                    &cross_kv[bi].0,
                    &cross_kv[bi].1,
                    slen,
                    self.n_heads,
                    self.d_kv,
                    None,
                    true,
                );
                for i in 0..d_model {
                    dh[i] += ca[i];
                }

                let n2 = rms_norm(&dh, 1, d_model, &b.ln2);
                let o = b.ffn.forward(&n2, 1);
                for i in 0..d_model {
                    dh[i] += o[i];
                }
            }

            let dnorm = rms_norm(&dh, 1, d_model, &self.dec_final_ln);
            let logits = self.lm_head.forward(&dnorm, 1);
            let next_id = logits
                .iter()
                .enumerate()
                .max_by(|a, b| a.1.total_cmp(b.1))
                .map(|(i, _)| i as u32)
                .unwrap_or(1);

            if next_id == 1 {
                break;
            }
            let n_out = out_ids.len();
            if n_out >= 3 && out_ids[n_out - 3..].iter().all(|&t| t == next_id) {
                break;
            }
            out_ids.push(next_id);
            cur_token = next_id;
        }

        let decoded = self.tok.decode(&out_ids);
        if decoded.is_empty() {
            chunk.to_string()
        } else {
            decoded
        }
    }

    pub fn cleanup(&self, text: &str) -> String {
        let trimmed = text.trim();
        if trimmed.is_empty() {
            return String::new();
        }
        let max_words = if self.prompt_prefix.is_empty() { 36 } else { 28 };
        let chunks = split_chunks(trimmed, max_words, !self.prompt_prefix.is_empty());
        let cleaned: Vec<String> = chunks.into_iter().map(|c| self.run_chunk(&c)).collect();
        cleaned.join(" ")
    }
}

fn split_chunks(text: &str, max_words: usize, split_every_sentence: bool) -> Vec<String> {
    let mut chunks = Vec::new();
    let mut current = Vec::new();
    for word in text.split_whitespace() {
        current.push(word);
        let ends_sentence = word.ends_with('.') || word.ends_with('?') || word.ends_with('!');
        let min_sentence_words = if split_every_sentence { 2 } else { 6 };
        if current.len() >= max_words || (ends_sentence && current.len() >= min_sentence_words) {
            chunks.push(current.join(" "));
            current.clear();
        }
    }
    if !current.is_empty() {
        chunks.push(current.join(" "));
    }
    chunks
}
