//! Offline Open-Unmix separation for live vocal mixing or WAV export.
use super::*;
use crate::decode::{resampler::StreamResampler, SourceKind, SymphoniaDecoder};
use crate::mixer::KaraokeStem;
use std::io::{Seek, Write};
use std::sync::{
    atomic::{AtomicBool, Ordering},
    Arc,
};

// Interleaved samples. Blend adjacent predictions over ~370 ms because the
// bidirectional model sees different context at each end of a window.
const WINDOW: usize = (FIXED_FRAMES - 1) * HOP * CHANNELS;
const OVERLAP: usize = 16 * HOP * CHANNELS;
const RATE: u32 = SAMPLE_RATE as u32;
const LIMIT: usize = RATE as usize * 600 * CHANNELS;

#[derive(uniffi::Object, Default)]
pub struct KaraokeJob {
    cancelled: AtomicBool,
}

#[uniffi::export]
impl KaraokeJob {
    #[uniffi::constructor]
    pub fn new() -> Arc<Self> {
        Arc::new(Self::default())
    }

    pub fn cancel(&self) {
        self.cancelled.store(true, Ordering::Relaxed);
    }

    pub fn prepare_stem(&self, source: String, model_path: String) -> Option<Arc<KaraokeStem>> {
        if !self.available(&source, &model_path) {
            return None;
        }
        // One bounded, interleaved PCM16 vocal estimate. Never write a user recording
        // to disk. Keep the source's high frequencies and original dynamic range dry.
        let mut vocals = Vec::new();
        let mut source_rate = 0;
        self.separate(
            source.clone(),
            &model_path,
            |input, backing, rate, duration| {
                source_rate = rate;
                if vocals.is_empty() {
                    let samples = ((duration + 1.) * SAMPLE_RATE) as usize * CHANNELS;
                    vocals.try_reserve_exact(samples.min(LIMIT)).ok()?;
                }
                vocals.try_reserve_exact(backing.len()).ok()?;
                for (&original, &instrumental) in input.iter().zip(backing) {
                    let voice = original - instrumental;
                    if !voice.is_finite() {
                        return None;
                    }
                    vocals.push((voice * 32767.).round() as i16);
                }
                Some(())
            },
        )?;
        (!self.stopped()).then(|| {
            Arc::new(KaraokeStem {
                source,
                source_rate,
                rate: RATE,
                vocals,
            })
        })
    }

    pub fn prepare(&self, source: String, destination: String, model_path: String) -> bool {
        if !self.available(&source, &model_path) {
            return false;
        }
        let Ok(mut file) = std::fs::File::create_new(&destination) else {
            return false;
        };
        let result = self.write_track(source, &mut file, &model_path);
        drop(file);
        if result.is_none() || self.stopped() {
            let _ = std::fs::remove_file(destination);
            return false;
        }
        true
    }
}

impl KaraokeJob {
    fn available(&self, source: &str, model_path: &str) -> bool {
        if self.stopped() || !std::path::Path::new(source).is_absolute() || model_path.is_empty() {
            return false;
        }
        let marker = |suffix: &str| std::path::Path::new(&format!("{source}.{suffix}")).exists();
        if marker("failed")
            || marker("playback-cancelled")
            || (marker("grow") && !marker("complete"))
        {
            return false;
        }
        true
    }

    fn stopped(&self) -> bool {
        self.cancelled.load(Ordering::Relaxed)
    }

    fn write_track(&self, path: String, file: &mut std::fs::File, model_path: &str) -> Option<()> {
        file.write_all(&[0; 44]).ok()?;
        let written = self.separate(path, model_path, |_, output, _, _| {
            let mut bytes = Vec::with_capacity(output.len() * 2);
            for &sample in output {
                if !sample.is_finite() {
                    return None;
                }
                bytes.extend_from_slice(
                    &((sample.clamp(-1., 1.) * 32767.).round() as i16).to_le_bytes(),
                );
            }
            file.write_all(&bytes).ok()?;
            Some(())
        })?;
        file.rewind().ok()?;
        file.write_all(&wav_header(written)).ok()
    }

    fn separate(
        &self,
        path: String,
        model_path: &str,
        mut consume: impl FnMut(&[f32], &[f32], u32, f64) -> Option<()>,
    ) -> Option<usize> {
        let mut decoder =
            SymphoniaDecoder::open_available(&SourceKind::Path(path), &Default::default()).ok()?;
        let rate = decoder.sample_rate();
        let duration = decoder.duration_seconds()?;
        if !(8000..=192000).contains(&rate) || !(0.1..=600.0).contains(&duration) {
            return None;
        }
        let _budget = models::InferenceBudget::new(1);
        // Automix can be disabled or in efficient mode. Never reconfigure it.
        let mut private_model = None;
        let mut converter = StreamResampler::stereo(rate, RATE);
        let mut pcm = Vec::new();
        let mut tail = Vec::new();
        let mut written = 0;
        let mut eof = false;

        loop {
            while !eof && pcm.len() <= WINDOW {
                if self.stopped() {
                    return None;
                }
                let input = decoder.read_stereo(16384).ok()?;
                eof = input.is_empty();
                pcm.extend(if eof {
                    converter.flush()
                } else {
                    converter.process(&input)
                });
            }
            if self.stopped() || written + pcm.len() > LIMIT {
                return None;
            }
            let last = pcm.len() <= WINDOW;
            let block = &pcm[..pcm.len().min(WINDOW)];
            let (left, right): (Vec<_>, Vec<_>) =
                block.chunks_exact(2).map(|p| (p[0], p[1])).unzip();
            let spec = compute(&left, &right, SAMPLE_RATE)?;
            let predict = |model: &rten::Model| magnitudes(model, &spec, residual_mask);
            let mask = match models::with_vocal(predict) {
                Some(result) => result??,
                None => {
                    if private_model.is_none() {
                        private_model = Some(rten::Model::load_file(model_path).ok()?);
                    }
                    predict(private_model.as_ref()?)??
                }
            };
            if self.stopped() {
                return None;
            }
            let mut output = synthesize([&left, &right], spec.frames, &mask);
            blend(&mut output, &tail);
            let count = if last { output.len() } else { WINDOW - OVERLAP };
            consume(&block[..count], &output[..count], rate, duration)?;
            written += count;
            if last {
                break;
            }
            tail = output.split_off(count);
            pcm.drain(..count);
        }
        if (written as f64 / (CHANNELS as f64 * SAMPLE_RATE) - duration).abs() > 1.0 {
            return None;
        }
        Some(written)
    }
}

fn wav_header(samples: usize) -> Vec<u8> {
    let size = (samples * 2) as u32;
    let mut header = b"RIFF".to_vec();
    header.extend((size + 36).to_le_bytes());
    header.extend(b"WAVEfmt \x10\0\0\0\x01\0\x02\0");
    header.extend(RATE.to_le_bytes());
    header.extend((RATE * 4).to_le_bytes());
    header.extend(b"\x04\0\x10\0data");
    header.extend(size.to_le_bytes());
    header
}

fn blend(output: &mut [f32], tail: &[f32]) {
    for (i, &old) in tail.iter().enumerate() {
        let t = (i / CHANNELS) as f32 / (OVERLAP / CHANNELS - 1) as f32;
        output[i] = old * (1. - t) + output[i] * t;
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
                let gain = mask[row * FIXED_FRAMES + frame] as f64;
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
    fn overlap_has_exact_stereo_endpoints() {
        let mut output = vec![1.; OVERLAP + 2];
        blend(&mut output, &vec![0.; OVERLAP]);
        assert_eq!(&output[..2], &[0., 0.]);
        assert_eq!(&output[OVERLAP - 2..], &[1.; 4]);
        assert!(output.windows(2).all(|p| p[1] >= p[0]));
    }

    #[test]
    fn offline_file() {
        let dir = std::path::Path::new(env!("CARGO_MANIFEST_DIR"))
            .join("target")
            .join(format!("karaoke-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let source = dir.join("source.wav").to_str().unwrap().to_string();
        let dest = dir.join("alternate.wav").to_str().unwrap().to_string();
        let mut original = wav_header(2 * RATE as usize);
        for i in 0..RATE {
            let sample = (15000. * (i as f32 * 0.04).sin()) as i16;
            original.extend(sample.to_le_bytes());
            original.extend(sample.to_le_bytes());
        }
        std::fs::write(&source, &original).unwrap();
        let job = KaraokeJob::new();
        assert!(!job.prepare(source.clone(), source.clone(), "missing".into()));
        assert!(!job.prepare(source.clone(), dest.clone(), "missing".into()));
        assert!(!std::path::Path::new(&dest).exists());
        if let Ok(model) = std::env::var("KARAOKE_MODEL") {
            assert!(job.prepare(source.clone(), dest.clone(), model.clone()));
            let stem = job.prepare_stem(source.clone(), model).unwrap();
            assert_eq!(stem.vocals.len(), 2 * RATE as usize);
            assert_eq!(stem.source, source);
            let result = std::fs::read(&dest).unwrap();
            assert_eq!(result.len(), original.len());
            assert_ne!(result, original);
            assert!(result[44..].iter().any(|&v| v != 0));
            let mut decoder = SymphoniaDecoder::open_available(
                &SourceKind::Path(dest.clone()),
                &Default::default(),
            )
            .unwrap();
            assert_eq!(
                decoder.read_stereo(RATE as usize).unwrap().len(),
                2 * RATE as usize
            );
            std::fs::remove_file(&dest).unwrap();
        }
        job.cancel();
        assert!(job.prepare_stem(source.clone(), "unused".into()).is_none());
        assert!(!job.prepare(source.clone(), dest, "unused".into()));
        assert_eq!(std::fs::read(&source).unwrap(), original);
        std::fs::remove_dir_all(dir).unwrap();
    }
}
