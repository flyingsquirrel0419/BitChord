//! Prepare short, overlapping estimates on a worker, off the playback path.
use super::*;
use crate::decode::{resampler::StreamResampler, SourceKind, SymphoniaDecoder};
use crate::mixer::KaraokeStem;
use std::sync::{
    atomic::{AtomicBool, Ordering},
    Arc, Mutex,
};

const RATE: u32 = 44100;
const LENGTH: usize = 343980;

#[derive(uniffi::Object, Default)]
pub struct KaraokeJob {
    cancelled: AtomicBool,
    model: Mutex<Option<(String, rten::Model)>>,
}

#[uniffi::export]
impl KaraokeJob {
    #[uniffi::constructor]
    pub fn new() -> Arc<Self> {
        Arc::new(Self::default())
    }
    pub fn cancel(&self) {
        self.cancelled.store(true, Ordering::Relaxed)
    }
    pub fn prepare_window(
        &self,
        source: String,
        model_path: String,
        start: f64,
        four: bool,
    ) -> Option<Arc<KaraokeStem>> {
        let stopped = || self.cancelled.load(Ordering::Relaxed);
        if stopped() || !start.is_finite() || start < 0. {
            return None;
        }
        let mut decoder = SymphoniaDecoder::open_available(
            &SourceKind::Path(source.clone()),
            &Default::default(),
        )
        .ok()?;
        let rate = decoder.sample_rate();
        if decoder.channels() != 2 || !(8000..=192000).contains(&rate) {
            return None;
        }
        if start > 0. {
            decoder.seek_seconds(start).ok()?
        }
        let actual = decoder.position_seconds();
        if (start - actual).abs() > 0.1 {
            return None;
        }
        let mut converter = StreamResampler::stereo(rate, RATE);
        let mut pcm = Vec::with_capacity(LENGTH * 2 + 32768);
        while pcm.len() < LENGTH * 2 {
            if stopped() {
                return None;
            }
            let input = decoder.read_stereo(8192).ok()?;
            if input.is_empty() {
                pcm.extend(converter.flush());
                break;
            }
            pcm.extend(converter.process(&input));
        }
        if pcm.len() < LENGTH * 2
            && std::path::Path::new(&format!("{source}.grow")).exists()
            && !std::path::Path::new(&format!("{source}.complete")).exists()
        {
            return None;
        }
        pcm.truncate(LENGTH * 2);
        let (left, right): (Vec<_>, Vec<_>) = pcm.chunks_exact(2).map(|p| (p[0], p[1])).unzip();
        if left.len() <= FFT / 2 + 1 || stopped() {
            return None;
        }
        let _budget = models::InferenceBudget::new(if four { 2 } else { 1 });
        let mut cache = self.model.lock().ok()?;
        if cache.as_ref().map(|m| &m.0) != Some(&model_path) {
            *cache = None;
            let m = if four {
                scnet::load(&model_path)?
            } else {
                rten::Model::load_file(&model_path).ok()?
            };
            *cache = Some((model_path, m));
        }
        let m = &cache.as_ref()?.1;
        let channels = [left.as_slice(), right.as_slice()];
        let frames = left.len() / HOP + 1;
        let masks = if four {
            scnet::masks(m, channels, frames)?
        } else {
            let spec = compute(&left, &right, SAMPLE_RATE)?;
            let mut mask = magnitudes(m, &spec, residual_mask)??;
            for v in &mut mask {
                *v = 1. - *v
            }
            vec![mask]
        };
        let mut parts = Vec::new();
        for mask in masks {
            if stopped() {
                return None;
            }
            let pcm = synthesize(channels, frames, &mask);
            if !pcm.iter().all(|s| s.is_finite()) {
                return None;
            }
            parts.push(
                pcm.into_iter()
                    .map(|v| (v * 32767.).round() as i16)
                    .collect(),
            );
        }
        Some(Arc::new(KaraokeStem {
            source,
            source_rate: rate,
            start: actual,
            parts,
        }))
    }
}

fn residual_mask(mix: &[f32], vocals: &[f32]) -> Option<Vec<f32>> {
    mix.iter()
        .zip(vocals)
        .map(|(&m, &v)| {
            if !m.is_finite() || !v.is_finite() {
                return None;
            }
            Some(1.0 - (v / m.max(1e-8)).clamp(0., 1.))
        })
        .collect()
}

// Recompute phase to bound peak memory during model execution. Reflection
// matches compute(); conj(FFT(conj(X))) / N is the inverse transform.
fn synthesize(sources: [&[f32]; CHANNELS], frames: usize, mask: &[f32]) -> Vec<f32> {
    let len = sources[0].len();
    let window = hann_window(FFT);
    let mut out = vec![0.; len * CHANNELS];
    let mut weights = vec![0.; len];
    let mut bins = vec![Complex { re: 0., im: 0. }; FFT];
    for frame in 0..frames {
        let start = frame * HOP;
        for (channel, source) in sources.iter().enumerate() {
            for (i, bin) in bins.iter_mut().enumerate() {
                let pos = (start + i).abs_diff(FFT / 2);
                let index = if pos < len { pos } else { 2 * len - 2 - pos };
                *bin = Complex {
                    re: source[index] as f64 * window[i],
                    im: 0.,
                };
            }
            fft(&mut bins);
            for (i, bin) in bins.iter_mut().enumerate() {
                let row = channel * BINS + i.min(FFT - i);
                let gain = mask[row * (mask.len() / (BINS * CHANNELS)) + frame] as f64;
                bin.re *= gain;
                bin.im *= -gain;
            }
            fft(&mut bins);
            for i in 0..FFT {
                let Some(pos) = (start + i).checked_sub(FFT / 2) else {
                    continue;
                };
                if pos >= len {
                    break;
                }
                out[pos * CHANNELS + channel] += (bins[i].re * window[i] / FFT as f64) as f32;
                if channel == 0 {
                    weights[pos] += (window[i] * window[i]) as f32;
                }
            }
        }
    }
    for (pair, weight) in out.chunks_exact_mut(2).zip(weights) {
        pair[0] /= weight;
        pair[1] /= weight;
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn stereo_identity_and_vocal_removal_include_ragged_edges() {
        let left: Vec<f32> = (0..(9 * HOP + 89))
            .map(|i| (i as f32 * 0.17).sin())
            .collect();
        let right: Vec<_> = left.iter().map(|x| x * -0.2).collect();
        let frames = left.len() / HOP + 1;
        let mut gains = vec![1.; CHANNELS * BINS * FIXED_FRAMES];
        gains[BINS * FIXED_FRAMES..].fill(0.);
        let pcm = synthesize([&left, &right], frames, &gains);
        for (pair, x) in pcm.chunks_exact(2).zip(left) {
            assert!((pair[0] - x).abs() < 1e-6);
            assert_eq!(pair[1], 0.);
        }
        assert_eq!(
            residual_mask(&[0., 1., 1.], &[0., 0.25, 2.]).unwrap(),
            [1., 0.75, 0.]
        );
        assert!(residual_mask(&[1.], &[f32::NAN]).is_none());
    }

    #[test]
    fn selective_mask_removes_one_tone_and_preserves_the_other() {
        let len = 4 * FFT;
        let phase = |i: usize| std::f32::consts::TAU * i as f32 / FFT as f32;
        let input: Vec<_> = (0..len)
            .map(|i| 0.5 * ((32. * phase(i)).sin() + (96. * phase(i)).cos()))
            .collect();
        let mut mask = vec![1.; CHANNELS * BINS * FIXED_FRAMES];
        for channel in 0..CHANNELS {
            for bin in 30..=34 {
                let start = (channel * BINS + bin) * FIXED_FRAMES;
                mask[start..start + FIXED_FRAMES].fill(0.);
            }
        }
        let output = synthesize([&input, &input], len / HOP + 1, &mask);
        for i in FFT..len - FFT {
            assert!((output[i * 2] - 0.5 * (96. * phase(i)).cos()).abs() < 0.001);
        }
    }

    #[test]
    fn installed_models_on_synthetic_stereo() {
        for (name, four) in [("KARAOKE_MODEL", false), ("SCNET_MODEL", true)] {
            let Ok(model) = std::env::var(name) else {
                continue;
            };
            let source = std::env::var("KARAOKE_FIXTURE").unwrap();
            let job = KaraokeJob::new();
            let result = job
                .prepare_window(source.clone(), model.clone(), 7.3, four)
                .unwrap();
            assert_eq!(result.parts.len(), if four { 4 } else { 1 });
            assert!(result
                .parts
                .iter()
                .all(|v| v.len() == 2 * LENGTH && v.iter().any(|&x| x != 0)));
            job.cancel();
            assert!(job.prepare_window(source, model, 0., four).is_none());
        }
    }
}
