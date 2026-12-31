use serde_json::Value;
use std::collections::HashMap;
use std::fs;
use std::path::Path;

const D_MODEL: usize = 256;
const N_HEADS: usize = 4;
const D_KV: usize = 64;
const N_LAYERS: usize = 4;

struct RawTensor {
    dims: Vec<usize>,
    floats: Vec<f32>,
    ints: Vec<i64>,
    raw: Vec<u8>,
}

fn read_varint(buf: &[u8], i: &mut usize) -> u64 {
    let mut val = 0u64;
    let mut shift = 0u32;
    while *i < buf.len() {
        let b = buf[*i];
        *i += 1;
        val |= ((b & 0x7f) as u64) << shift;
        if (b & 0x80) == 0 {
            break;
        }
        shift += 7;
    }
    val
}

fn iter_fields<'a>(buf: &'a [u8]) -> Vec<(u32, u32, &'a [u8], u64)> {
    let mut out: Vec<(u32, u32, &'a [u8], u64)> = Vec::new();
    let mut i = 0usize;
    while i < buf.len() {
        let tag = read_varint(buf, &mut i);
        let fn_num = (tag >> 3) as u32;
        let wt = (tag & 7) as u32;
        match wt {
            0 => {
                let v = read_varint(buf, &mut i);
                out.push((fn_num, wt, &[], v));
            }
            1 => {
                if i + 8 > buf.len() {
                    break;
                }
                let v = &buf[i..i + 8];
                i += 8;
                out.push((fn_num, wt, v, 0));
            }
            2 => {
                let l = read_varint(buf, &mut i) as usize;
                if i + l > buf.len() {
                    break;
                }
                let v = &buf[i..i + l];
                i += l;
                out.push((fn_num, wt, v, 0));
            }
            5 => {
                if i + 4 > buf.len() {
                    break;
                }
                let v = &buf[i..i + 4];
                i += 4;
                out.push((fn_num, wt, v, 0));
            }
            _ => break,
        }
    }
    out
}

fn parse_onnx_initializers(path: &Path) -> Result<HashMap<String, RawTensor>, String> {
    let data = fs::read(path).map_err(|e| format!("read {}: {e}", path.display()))?;
    let graph = iter_fields(&data)
        .into_iter()
        .find(|(fn_num, wt, _, _)| *fn_num == 7 && *wt == 2)
        .ok_or_else(|| "missing ONNX graph".to_string())?
        .2;

    let mut map = HashMap::new();
    for (fn_num, wt, bytes, _) in iter_fields(graph) {
        if fn_num != 5 || wt != 2 {
            continue;
        }
        let mut dims = Vec::new();
        let mut dtype = 0u32;
        let mut floats = Vec::new();
        let mut ints = Vec::new();
        let mut name = String::new();
        let mut raw = Vec::new();
        for (tfn, twt, tbytes, tval) in iter_fields(bytes) {
            match tfn {
                1 => {
                    if twt == 2 {
                        let mut j = 0;
                        while j < tbytes.len() {
                            dims.push(read_varint(tbytes, &mut j) as usize);
                        }
                    } else {
                        dims.push(tval as usize);
                    }
                }
                2 => dtype = tval as u32,
                4 => {
                    if twt == 2 {
                        for chunk in tbytes.chunks_exact(4) {
                            floats.push(f32::from_le_bytes(chunk.try_into().unwrap()));
                        }
                    } else if twt == 5 && tbytes.len() == 4 {
                        floats.push(f32::from_le_bytes(tbytes.try_into().unwrap()));
                    }
                }
                5 => {
                    if twt == 2 {
                        let mut j = 0;
                        while j < tbytes.len() {
                            ints.push(read_varint(tbytes, &mut j) as i32 as i64);
                        }
                    } else {
                        ints.push(tval as i32 as i64);
                    }
                }
                8 => name = String::from_utf8_lossy(tbytes).into_owned(),
                9 => raw = tbytes.to_vec(),
                _ => {}
            }
        }
        if floats.is_empty() && dtype == 1 && !raw.is_empty() {
            for chunk in raw.chunks_exact(4) {
                floats.push(f32::from_le_bytes(chunk.try_into().unwrap()));
            }
        }
        map.insert(
            name,
            RawTensor {
                dims,
                floats,
                ints,
                raw,
            },
        );
    }
    Ok(map)
}

struct QLinear {
    k: usize,
    n: usize,
    w_i8: Vec<i8>,
    scale: Vec<f32>,
}

impl QLinear {
    fn from_inits(inits: &HashMap<String, RawTensor>, prefix: &str) -> Result<Self, String> {
        let qname = format!("onnx::MatMul_{prefix}_quantized");
        let sname = format!("onnx::MatMul_{prefix}_scale");
        let qt = inits
            .get(&qname)
            .ok_or_else(|| format!("missing tensor {qname}"))?;
        let st = inits
            .get(&sname)
            .ok_or_else(|| format!("missing tensor {sname}"))?;
        if qt.dims.len() != 2 {
            return Err(format!("invalid dims for {qname}"));
        }
        let k = qt.dims[0];
        let n = qt.dims[1];
        if qt.raw.len() != k * n || st.floats.len() != n {
            return Err(format!("shape mismatch for {qname}"));
        }
        let w_i8: Vec<i8> = qt.raw.iter().map(|&b| b as i8).collect();
        Ok(Self {
            k,
            n,
            w_i8,
            scale: st.floats.clone(),
        })
    }

    fn forward(&self, x: &[f32], m: usize) -> Vec<f32> {
        let k = self.k;
        let n = self.n;
        let mut out = vec![0.0f32; m * n];
        for row in 0..m {
            let x_row = &x[row * k..(row + 1) * k];
            let o_row = &mut out[row * n..(row + 1) * n];
            for kk in 0..k {
                let xval = x_row[kk];
                if xval == 0.0 {
                    continue;
                }
                let w_row = &self.w_i8[kk * n..(kk + 1) * n];
                for nn in 0..n {
                    o_row[nn] += xval * (w_row[nn] as f32);
                }
            }
            for nn in 0..n {
                o_row[nn] *= self.scale[nn];
            }
        }
        out
    }
}

fn sorted_matmul_prefixes(inits: &HashMap<String, RawTensor>) -> Vec<String> {
    let mut ids: Vec<u32> = inits
        .keys()
        .filter_map(|k| {
            k.strip_prefix("onnx::MatMul_")
                .and_then(|rest| rest.strip_suffix("_quantized"))
                .and_then(|num| num.parse::<u32>().ok())
        })
        .collect();
    ids.sort();
    ids.into_iter().map(|id| id.to_string()).collect()
}

fn rms_norm(x: &[f32], m: usize, w: &[f32]) -> Vec<f32> {
    let mut out = vec![0.0f32; m * D_MODEL];
    for r in 0..m {
        let xr = &x[r * D_MODEL..(r + 1) * D_MODEL];
        let or = &mut out[r * D_MODEL..(r + 1) * D_MODEL];
        let mut ss = 0.0f32;
        for &v in xr {
            ss += v * v;
        }
        let inv = 1.0f32 / ((ss / D_MODEL as f32) + 1e-6f32).sqrt();
        for i in 0..D_MODEL {
            or[i] = xr[i] * inv * w[i];
        }
    }
    out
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

fn softmax_row(row: &mut [f32]) {
    let max_v = row.iter().copied().fold(f32::NEG_INFINITY, f32::max);
    let mut sum = 0.0f32;
    for v in row.iter_mut() {
        *v = (*v - max_v).exp();
        sum += *v;
    }
    let inv = if sum > 0.0 { 1.0 / sum } else { 0.0 };
    for v in row.iter_mut() {
        *v *= inv;
    }
}

struct BlockAttn {
    q: QLinear,
    k: QLinear,
    v: QLinear,
    o: QLinear,
}

struct EncBlock {
    ln0: Vec<f32>,
    attn: BlockAttn,
    ln1: Vec<f32>,
    wi: QLinear,
    wo: QLinear,
}

struct DecBlock {
    ln0: Vec<f32>,
    self_attn: BlockAttn,
    ln1: Vec<f32>,
    cross_attn: BlockAttn,
    ln2: Vec<f32>,
    wi: QLinear,
    wo: QLinear,
}

fn run_attn_qkv(
    attn: &BlockAttn,
    q: &[f32],
    q_len: usize,
    q_pos_offset: usize,
    k: &[f32],
    v: &[f32],
    kv_len: usize,
    rel_bias: Option<&[f32]>,
    bidirectional: bool,
) -> Vec<f32> {
    let mut ctx = vec![0.0f32; q_len * D_MODEL];
    for h in 0..N_HEADS {
        let h_off = h * D_KV;
        for qi in 0..q_len {
            let abs_q = q_pos_offset + qi;
            let mut scores = vec![0.0f32; kv_len];
            for kj in 0..kv_len {
                let mut dot = 0.0f32;
                let q_slice = &q[qi * D_MODEL + h_off..qi * D_MODEL + h_off + D_KV];
                let k_slice = &k[kj * D_MODEL + h_off..kj * D_MODEL + h_off + D_KV];
                for d in 0..D_KV {
                    dot += q_slice[d] * k_slice[d];
                }
                if let Some(rb) = rel_bias {
                    let b = rel_pos_bucket(kj as i32 - abs_q as i32, bidirectional);
                    dot += rb[b * N_HEADS + h];
                }
                scores[kj] = dot;
            }
            softmax_row(&mut scores);
            let out_slice = &mut ctx[qi * D_MODEL + h_off..qi * D_MODEL + h_off + D_KV];
            for kj in 0..kv_len {
                let w = scores[kj];
                if w == 0.0 {
                    continue;
                }
                let v_slice = &v[kj * D_MODEL + h_off..kj * D_MODEL + h_off + D_KV];
                for d in 0..D_KV {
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

fn dequant_u8_table(t: &RawTensor, scale: f32, zp: f32) -> Vec<f32> {
    t.raw.iter().map(|&b| ((b as f32) - zp) * scale).collect()
}

pub struct SpeakyT5Model {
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
        let enc_inits = parse_onnx_initializers(&dir.join("encoder_model_quant.onnx"))?;
        let dec_inits = parse_onnx_initializers(&dir.join("init_decoder_quant.onnx"))?;

        let emb_t = enc_inits
            .get("encoder.embed_tokens.weight_quantized")
            .ok_or_else(|| "missing embed_tokens".to_string())?;
        let emb_scale = enc_inits["encoder.embed_tokens.weight_scale"].floats[0];
        let emb_zp = *enc_inits["encoder.embed_tokens.weight_zero_point"]
            .ints
            .first()
            .unwrap_or(&0) as f32;
        let emb = dequant_u8_table(emb_t, emb_scale, emb_zp);

        let enc_rb_scale =
            enc_inits["encoder.block.0.layer.0.SelfAttention.relative_attention_bias.weight_scale"]
                .floats[0];
        let enc_rb_zp = *enc_inits
            ["encoder.block.0.layer.0.SelfAttention.relative_attention_bias.weight_zero_point"]
            .ints
            .first()
            .unwrap_or(&0) as f32;
        let enc_rb = dequant_u8_table(
            &enc_inits
                ["encoder.block.0.layer.0.SelfAttention.relative_attention_bias.weight_quantized"],
            enc_rb_scale,
            enc_rb_zp,
        );

        let dec_rb_scale =
            dec_inits["decoder.block.0.layer.0.SelfAttention.relative_attention_bias.weight_scale"]
                .floats[0];
        let dec_rb_zp = *dec_inits
            ["decoder.block.0.layer.0.SelfAttention.relative_attention_bias.weight_zero_point"]
            .ints
            .first()
            .unwrap_or(&0) as f32;
        let dec_rb = dequant_u8_table(
            &dec_inits
                ["decoder.block.0.layer.0.SelfAttention.relative_attention_bias.weight_quantized"],
            dec_rb_scale,
            dec_rb_zp,
        );

        let enc_mm = sorted_matmul_prefixes(&enc_inits);
        if enc_mm.len() != N_LAYERS * 6 {
            return Err(format!("unexpected encoder layers count: {}", enc_mm.len()));
        }
        let mut enc_blocks = Vec::with_capacity(N_LAYERS);
        for b in 0..N_LAYERS {
            let base = b * 6;
            enc_blocks.push(EncBlock {
                ln0: enc_inits[&format!("encoder.block.{b}.layer.0.layer_norm.weight")]
                    .floats
                    .clone(),
                attn: BlockAttn {
                    q: QLinear::from_inits(&enc_inits, &enc_mm[base])?,
                    k: QLinear::from_inits(&enc_inits, &enc_mm[base + 1])?,
                    v: QLinear::from_inits(&enc_inits, &enc_mm[base + 2])?,
                    o: QLinear::from_inits(&enc_inits, &enc_mm[base + 3])?,
                },
                ln1: enc_inits[&format!("encoder.block.{b}.layer.1.layer_norm.weight")]
                    .floats
                    .clone(),
                wi: QLinear::from_inits(&enc_inits, &enc_mm[base + 4])?,
                wo: QLinear::from_inits(&enc_inits, &enc_mm[base + 5])?,
            });
        }
        let enc_final_ln = enc_inits["encoder.final_layer_norm.weight"].floats.clone();

        let dec_mm = sorted_matmul_prefixes(&dec_inits);
        if dec_mm.len() != N_LAYERS * 10 + 1 {
            return Err(format!("unexpected decoder layers count: {}", dec_mm.len()));
        }
        let mut dec_blocks = Vec::with_capacity(N_LAYERS);
        for b in 0..N_LAYERS {
            let base = b * 10;
            dec_blocks.push(DecBlock {
                ln0: dec_inits[&format!("decoder.block.{b}.layer.0.layer_norm.weight")]
                    .floats
                    .clone(),
                self_attn: BlockAttn {
                    q: QLinear::from_inits(&dec_inits, &dec_mm[base])?,
                    k: QLinear::from_inits(&dec_inits, &dec_mm[base + 1])?,
                    v: QLinear::from_inits(&dec_inits, &dec_mm[base + 2])?,
                    o: QLinear::from_inits(&dec_inits, &dec_mm[base + 3])?,
                },
                ln1: dec_inits[&format!("decoder.block.{b}.layer.1.layer_norm.weight")]
                    .floats
                    .clone(),
                cross_attn: BlockAttn {
                    q: QLinear::from_inits(&dec_inits, &dec_mm[base + 4])?,
                    k: QLinear::from_inits(&dec_inits, &dec_mm[base + 5])?,
                    v: QLinear::from_inits(&dec_inits, &dec_mm[base + 6])?,
                    o: QLinear::from_inits(&dec_inits, &dec_mm[base + 7])?,
                },
                ln2: dec_inits[&format!("decoder.block.{b}.layer.2.layer_norm.weight")]
                    .floats
                    .clone(),
                wi: QLinear::from_inits(&dec_inits, &dec_mm[base + 8])?,
                wo: QLinear::from_inits(&dec_inits, &dec_mm[base + 9])?,
            });
        }
        let dec_final_ln = dec_inits["decoder.final_layer_norm.weight"].floats.clone();
        let lm_head = QLinear::from_inits(&dec_inits, &dec_mm[N_LAYERS * 10])?;

        Ok(Self {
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
        let ids = self.tok.encode(chunk);
        let slen = ids.len();
        if slen <= 1 || slen > 256 {
            return chunk.to_string();
        }

        let mut h = vec![0.0f32; slen * D_MODEL];
        for (i, &id) in ids.iter().enumerate() {
            let idx = (id as usize) * D_MODEL;
            if idx + D_MODEL <= self.emb.len() {
                h[i * D_MODEL..(i + 1) * D_MODEL].copy_from_slice(&self.emb[idx..idx + D_MODEL]);
            }
        }
        for b in &self.enc_blocks {
            let n0 = rms_norm(&h, slen, &b.ln0);
            let q = b.attn.q.forward(&n0, slen);
            let k = b.attn.k.forward(&n0, slen);
            let v = b.attn.v.forward(&n0, slen);
            let a = run_attn_qkv(&b.attn, &q, slen, 0, &k, &v, slen, Some(&self.enc_rb), true);
            for i in 0..h.len() {
                h[i] += a[i];
            }
            let n1 = rms_norm(&h, slen, &b.ln1);
            let mut f = b.wi.forward(&n1, slen);
            for val in &mut f {
                if *val < 0.0 {
                    *val = 0.0;
                }
            }
            let o = b.wo.forward(&f, slen);
            for i in 0..h.len() {
                h[i] += o[i];
            }
        }
        let enc_out = rms_norm(&h, slen, &self.enc_final_ln);

        // Precompute cross-attention K and V once for the whole utterance.
        let mut cross_kv: Vec<(Vec<f32>, Vec<f32>)> = Vec::with_capacity(N_LAYERS);
        for b in &self.dec_blocks {
            let ck = b.cross_attn.k.forward(&enc_out, slen);
            let cv = b.cross_attn.v.forward(&enc_out, slen);
            cross_kv.push((ck, cv));
        }

        let mut self_k_cache: Vec<Vec<f32>> = (0..N_LAYERS).map(|_| Vec::new()).collect();
        let mut self_v_cache: Vec<Vec<f32>> = (0..N_LAYERS).map(|_| Vec::new()).collect();

        let max_steps = (slen * 2 + 12).min(128);
        let mut out_ids = Vec::with_capacity(max_steps);
        let mut cur_token = 0u32; // <pad> = decoder_start_token_id

        for step in 0..max_steps {
            let idx = (cur_token as usize) * D_MODEL;
            let mut dh = vec![0.0f32; D_MODEL];
            if idx + D_MODEL <= self.emb.len() {
                dh.copy_from_slice(&self.emb[idx..idx + D_MODEL]);
            }

            for (bi, b) in self.dec_blocks.iter().enumerate() {
                let n0 = rms_norm(&dh, 1, &b.ln0);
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
                    Some(&self.dec_rb),
                    false,
                );
                for i in 0..D_MODEL {
                    dh[i] += sa[i];
                }

                let n1 = rms_norm(&dh, 1, &b.ln1);
                let cq = b.cross_attn.q.forward(&n1, 1);
                let ca = run_attn_qkv(
                    &b.cross_attn,
                    &cq,
                    1,
                    step,
                    &cross_kv[bi].0,
                    &cross_kv[bi].1,
                    slen,
                    None,
                    true,
                );
                for i in 0..D_MODEL {
                    dh[i] += ca[i];
                }

                let n2 = rms_norm(&dh, 1, &b.ln2);
                let mut f = b.wi.forward(&n2, 1);
                for val in &mut f {
                    if *val < 0.0 {
                        *val = 0.0;
                    }
                }
                let o = b.wo.forward(&f, 1);
                for i in 0..D_MODEL {
                    dh[i] += o[i];
                }
            }

            let dnorm = rms_norm(&dh, 1, &self.dec_final_ln);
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
            // Guard against repetition loops.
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
        // Process manageable sentence/word chunks so long dictations stay fast & accurate.
        let chunks = split_chunks(trimmed, 36);
        let cleaned: Vec<String> = chunks.into_iter().map(|c| self.run_chunk(&c)).collect();
        cleaned.join(" ")
    }
}

fn split_chunks(text: &str, max_words: usize) -> Vec<String> {
    let mut chunks = Vec::new();
    let mut current = Vec::new();
    for word in text.split_whitespace() {
        current.push(word);
        let ends_sentence = word.ends_with('.') || word.ends_with('?') || word.ends_with('!');
        if current.len() >= max_words || (ends_sentence && current.len() >= 6) {
            chunks.push(current.join(" "));
            current.clear();
        }
    }
    if !current.is_empty() {
        chunks.push(current.join(" "));
    }
    chunks
}
