use std::collections::HashMap;
use std::fs;
use std::path::Path;

pub struct RawTensor {
    pub dims: Vec<usize>,
    pub dtype: u32,
    pub floats: Vec<f32>,
    pub ints: Vec<i64>,
    pub raw: Vec<u8>,
}

pub fn read_varint(buf: &[u8], i: &mut usize) -> u64 {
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

pub fn iter_fields<'a>(buf: &'a [u8]) -> Vec<(u32, u32, &'a [u8], u64)> {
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

pub struct ParsedOnnxGraph {
    pub inits: HashMap<String, RawTensor>,
    pub matmul_nodes: Vec<(String, String)>,
    /// (op, node name, input tensor names) for every node in the main graph.
    pub node_io: Vec<(String, String, Vec<String>)>,
}

fn collect_matmul_nodes<'a>(graph_bytes: &'a [u8], out: &mut Vec<(String, String)>) {
    let mut fallback_branch: Option<&'a [u8]> = None;
    for (fn_num, wt, bytes, _) in iter_fields(graph_bytes) {
        if fn_num != 1 || wt != 2 {
            continue;
        }
        let mut op = String::new();
        let mut name = String::new();
        let mut ins = Vec::new();
        let mut else_sg: Option<&'a [u8]> = None;
        for (nfn, nwt, nv, _) in iter_fields(bytes) {
            match nfn {
                1 => ins.push(String::from_utf8_lossy(nv).into_owned()),
                3 => name = String::from_utf8_lossy(nv).into_owned(),
                4 => op = String::from_utf8_lossy(nv).into_owned(),
                5 if nwt == 2 => {
                    let mut attr_name = String::new();
                    let mut attr_sg: Option<&'a [u8]> = None;
                    for (afn, awt, av, _) in iter_fields(nv) {
                        if afn == 1 {
                            attr_name = String::from_utf8_lossy(av).into_owned();
                        } else if afn == 6 && awt == 2 {
                            attr_sg = Some(av);
                        }
                    }
                    if attr_name == "else_branch" {
                        else_sg = attr_sg;
                    }
                }
                _ => {}
            }
        }
        if op == "MatMulInteger" && ins.len() >= 2 {
            out.push((name, ins[1].clone()));
        } else if op == "If" && else_sg.is_some() {
            fallback_branch = else_sg;
        }
    }
    if out.is_empty() {
        if let Some(sg) = fallback_branch {
            collect_matmul_nodes(sg, out);
        }
    }
}

pub fn parse_onnx(path: &Path) -> Result<ParsedOnnxGraph, String> {
    let data = fs::read(path).map_err(|e| format!("read {}: {e}", path.display()))?;
    let graph = iter_fields(&data)
        .into_iter()
        .find(|(fn_num, wt, _, _)| *fn_num == 7 && *wt == 2)
        .ok_or_else(|| "missing ONNX graph".to_string())?
        .2;

    let mut inits = HashMap::new();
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
        inits.insert(
            name,
            RawTensor {
                dims,
                dtype,
                floats,
                ints,
                raw,
            },
        );
    }

    let mut matmul_nodes = Vec::new();
    collect_matmul_nodes(graph, &mut matmul_nodes);
    let node_io = collect_node_io(graph);

    Ok(ParsedOnnxGraph { inits, matmul_nodes, node_io })
}

pub struct QLinear {
    pub k: usize,
    pub n: usize,
    pub w_i16: Vec<i16>,
    pub scale: Vec<f32>,
    pub scalar_scale: Option<f32>,
    pub bias: Option<Vec<f32>>,
}

impl QLinear {
    pub fn from_weight_tensor(
        inits: &HashMap<String, RawTensor>,
        wname: &str,
        bias_name: Option<&str>,
    ) -> Result<Self, String> {
        let sname = wname
            .strip_suffix("_quantized")
            .map(|p| format!("{p}_scale"))
            .ok_or_else(|| format!("unexpected weight name {wname}"))?;
        let zname = wname
            .strip_suffix("_quantized")
            .map(|p| format!("{p}_zero_point"));
        let qt = inits
            .get(wname)
            .ok_or_else(|| format!("missing tensor {wname}"))?;
        let st = inits
            .get(&sname)
            .ok_or_else(|| format!("missing tensor {sname}"))?;
        if qt.dims.len() != 2 {
            return Err(format!("invalid dims for {wname}"));
        }
        let k = qt.dims[0];
        let n = qt.dims[1];
        if qt.raw.len() != k * n {
            return Err(format!("shape mismatch for {wname}"));
        }

        let zt = zname.as_ref().and_then(|zn| inits.get(zn));
        let scalar_zp: i16 = zt
            .and_then(|t| {
                if !t.ints.is_empty() {
                    Some(t.ints[0] as i16)
                } else if !t.raw.is_empty() {
                    Some(if qt.dtype == 2 { t.raw[0] as i16 } else { (t.raw[0] as i8) as i16 })
                } else {
                    None
                }
            })
            .unwrap_or(0);
        let vec_zp: Option<Vec<i16>> = zt.and_then(|t| {
            if t.ints.len() == n {
                Some(t.ints.iter().map(|&v| v as i16).collect())
            } else if t.raw.len() == n {
                Some(
                    t.raw
                        .iter()
                        .map(|&b| if qt.dtype == 2 { b as i16 } else { (b as i8) as i16 })
                        .collect(),
                )
            } else {
                None
            }
        });

        let mut w_i16 = Vec::with_capacity(k * n);
        if let Some(ref vz) = vec_zp {
            for kk in 0..k {
                for nn in 0..n {
                    let b = qt.raw[kk * n + nn];
                    let val = if qt.dtype == 2 { b as i16 } else { (b as i8) as i16 };
                    w_i16.push(val - vz[nn]);
                }
            }
        } else {
            for &b in &qt.raw {
                let val = if qt.dtype == 2 { b as i16 } else { (b as i8) as i16 };
                w_i16.push(val - scalar_zp);
            }
        }

        let scalar_scale = if st.floats.len() == 1 {
            Some(st.floats[0])
        } else if st.floats.len() == n {
            None
        } else {
            return Err(format!("scale len {} != 1 or {} for {sname}", st.floats.len(), n));
        };
        let bias = bias_name.and_then(|bn| inits.get(bn).map(|t| t.floats.clone()));
        Ok(Self {
            k,
            n,
            w_i16,
            scale: st.floats.clone(),
            scalar_scale,
            bias,
        })
    }

    pub fn forward(&self, x: &[f32], m: usize) -> Vec<f32> {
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
                let w_row = &self.w_i16[kk * n..(kk + 1) * n];
                for nn in 0..n {
                    o_row[nn] += xval * (w_row[nn] as f32);
                }
            }
            if let Some(s) = self.scalar_scale {
                for nn in 0..n {
                    o_row[nn] *= s;
                }
            } else {
                for nn in 0..n {
                    o_row[nn] *= self.scale[nn];
                }
            }
            if let Some(ref b) = self.bias {
                for nn in 0..n {
                    o_row[nn] += b[nn];
                }
            }
        }
        out
    }
}

pub fn find_tensor_by_suffix<'a>(
    inits: &'a HashMap<String, RawTensor>,
    suffixes: &[&str],
) -> Option<&'a RawTensor> {
    for suf in suffixes {
        if let Some(t) = inits.get(*suf) {
            return Some(t);
        }
    }
    None
}

fn collect_node_io(graph_bytes: &[u8]) -> Vec<(String, String, Vec<String>)> {
    let mut out = Vec::new();
    for (fn_num, wt, bytes, _) in iter_fields(graph_bytes) {
        if fn_num != 1 || wt != 2 {
            continue;
        }
        let mut op = String::new();
        let mut name = String::new();
        let mut ins = Vec::new();
        for (nfn, _nwt, nv, _) in iter_fields(bytes) {
            match nfn {
                1 => ins.push(String::from_utf8_lossy(nv).into_owned()),
                3 => name = String::from_utf8_lossy(nv).into_owned(),
                4 => op = String::from_utf8_lossy(nv).into_owned(),
                _ => {}
            }
        }
        if !op.is_empty() {
            out.push((op, name, ins));
        }
    }
    out
}

pub fn find_node_weight<'a>(nodes: &'a [(String, String)], contains: &str) -> Option<&'a str> {
    nodes
        .iter()
        .find(|(nm, _)| nm.contains(contains))
        .map(|(_, w)| w.as_str())
}

pub fn dequant_u8_table(t: &RawTensor, scale: f32, zp: f32) -> Vec<f32> {
    t.raw.iter().map(|&b| ((b as f32) - zp) * scale).collect()
}

pub fn softmax_row(row: &mut [f32]) {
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
