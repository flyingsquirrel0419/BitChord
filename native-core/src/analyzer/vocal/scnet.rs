//! SCNet v1.12 preprocessing and power shares, following TeamBitChord/BitChord
//! 115cde8, StemSeparator.kt. Expand the pinned ORT-specific LSTM weights in
//! memory once, keeping the original model untouched on disk.
use super::*;
use onnx_protobuf::{Message, ModelProto};
use rten_tensor::NdTensorView;
use sha2::{Digest, Sha256};

const FRAMES: usize = 338;
const PAD: usize = (FRAMES - 1) * HOP;
const SIZE: usize = BINS * FRAMES;

pub(super) fn load(path: &str) -> Option<rten::Model> {
    let bytes = std::fs::read(path).ok()?;
    if format!("{:x}", Sha256::digest(&bytes))
        != "2b7ea1b451dc18a4c51d25ffbd4e4b3d4570bd9a1798425ba421f05b29abede5"
    {
        return None;
    }
    let mut model = ModelProto::parse_from_bytes(&bytes).ok()?;
    drop(bytes);
    let g = model.graph.as_mut()?;
    for node in &mut g.node {
        if node.op_type != "DynamicQuantizeLSTM" {
            continue;
        }
        for i in 1..=2 {
            let get = |j: usize| g.initializer.iter().find(|t| t.name == node.input[j]);
            let scales = get(6 + 2 * i)?.float_data.clone();
            let zeros = get(7 + 2 * i)?.int32_data.clone();
            let w = g.initializer.iter_mut().find(|t| t.name == node.input[i])?;
            let (rows, cols) = (w.dims[1] as usize, w.dims[2] as usize);
            let mut out = Vec::with_capacity(w.raw_data.len() * 4);
            for d in 0..2 {
                for c in 0..cols {
                    for r in 0..rows {
                        let q = w.raw_data[(d * rows + r) * cols + c] as i8;
                        out.extend_from_slice(
                            &(((q as i32 - zeros[d]) as f32) * scales[d]).to_le_bytes(),
                        );
                    }
                }
            }
            w.raw_data = out;
            w.dims.swap(1, 2);
            w.data_type = 1;
        }
        node.input.truncate(7);
        node.op_type = "LSTM".into();
        node.domain.clear();
    }
    let graph = model.write_to_bytes().ok()?;
    drop(model);
    rten::Model::load(graph).ok()
}

pub(super) fn masks(
    model: &rten::Model,
    channels: [&[f32]; 2],
    frames: usize,
) -> Option<Vec<Vec<f32>>> {
    let mut x = vec![0f32; 4 * SIZE];
    let mut bins = vec![Complex { re: 0., im: 0. }; FFT];
    for (ch, samples) in channels.iter().enumerate() {
        for f in 0..FRAMES {
            for (i, b) in bins.iter_mut().enumerate() {
                let n = (f * HOP + i).abs_diff(FFT / 2);
                let k = if n < PAD { n } else { 2 * PAD - 2 - n };
                b.re = samples.get(k).copied().unwrap_or(0.) as f64;
                b.im = 0.;
            }
            fft(&mut bins);
            for (k, b) in bins[..BINS].iter().enumerate() {
                let i = ch * 2 * SIZE + k * FRAMES + f;
                x[i] = b.re as f32 / 64.;
                x[i + SIZE] = b.im as f32 / 64.;
            }
        }
    }
    let mean = (x.iter().map(|&v| v as f64).sum::<f64>() / x.len() as f64) as f32;
    let std = (x.iter().map(|v| ((v - mean) as f64).powi(2)).sum::<f64>() / (x.len() - 1) as f64)
        .sqrt() as f32;
    for v in &mut x {
        *v = (*v - mean) / (std + 1e-5)
    }
    let tensor = NdTensorView::from_data([1, 4, BINS, FRAMES], x.as_slice());
    let outputs = model
        .run(
            vec![(model.input_ids()[0], tensor.into())],
            model.output_ids(),
            Some(models::run_options()),
        )
        .ok()?;
    let y = outputs.first()?.as_tensor_view::<f32>()?;
    let y = y.data()?;
    if y.len() != 16 * SIZE || frames > FRAMES {
        return None;
    }
    let mut masks = vec![vec![0.; 2 * BINS * frames]; 4];
    for ch in 0..2 {
        for k in 0..BINS {
            for f in 0..frames {
                let power: [f32; 4] = std::array::from_fn(|s| {
                    let i = (s * 4 + ch * 2) * SIZE + k * FRAMES + f;
                    (y[i] * std + mean).powi(2) + (y[i + SIZE] * std + mean).powi(2)
                });
                let sum = power.iter().sum::<f32>();
                if !sum.is_finite() {
                    return None;
                }
                for s in 0..4 {
                    masks[s][(ch * BINS + k) * frames + f] =
                        if sum > 0. { power[s] / sum } else { 0.25 };
                }
            }
        }
    }
    Some(masks)
}
