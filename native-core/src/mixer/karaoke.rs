//! Stereo center reduction. Two bilinear one-pole filters isolate the vocal
//! band of the mid signal without delaying the side signal.
use std::sync::Arc;

#[derive(uniffi::Object)]
pub struct KaraokeStem {
    pub(crate) source: String,
    pub(crate) source_rate: u32,
    pub(crate) rate: u32,
    pub(crate) vocals: Vec<i16>,
}

impl KaraokeStem {
    fn sample(&self, frame: u64) -> Option<[f32; 2]> {
        let time = frame * self.rate as u64;
        let index = (time / self.source_rate as u64) as usize * 2;
        let t = (time % self.source_rate as u64) as f32 / self.source_rate as f32;
        let pair = self.vocals.get(index..index + 2)?;
        let next = self.vocals.get(index + 2..index + 4).unwrap_or(pair);
        Some(std::array::from_fn(|i| {
            (pair[i] as f32 * (1. - t) + next[i] as f32 * t) / 32767.
        }))
    }
}

#[derive(Default)]
pub(crate) struct Karaoke {
    stem: Option<Arc<KaraokeStem>>,
    blend: f32,
    target: f32,
    amount: f32,
    rate: u32,
    step: f32,
    bass: LowPass,
    treble: LowPass,
}

#[derive(Default)]
struct LowPass {
    gain: f32,
    memory: f32,
}

impl LowPass {
    fn new(hz: f32, rate: f32) -> Self {
        let g = (std::f32::consts::PI * hz.min(rate * 0.45) / rate).tan();
        Self {
            gain: g / (1.0 + g),
            memory: 0.0,
        }
    }

    fn process(&mut self, input: f32) -> f32 {
        let delta = self.gain * (input - self.memory);
        let output = self.memory + delta;
        self.memory = output + delta;
        output
    }
}

impl Karaoke {
    pub(crate) fn set_reduction(&mut self, amount: f32) {
        self.target = if amount.is_finite() {
            amount.clamp(0.0, 1.0)
        } else {
            0.0
        };
    }

    pub(crate) fn active(&self) -> bool {
        self.amount > 0.0 || self.target > 0.0
    }

    pub(crate) fn flush(&mut self) {
        self.bass.memory = 0.0;
        self.treble.memory = 0.0;
        self.amount = self.target;
    }

    pub(crate) fn attach(&mut self, stem: Arc<KaraokeStem>) {
        self.stem = Some(stem);
    }

    pub(crate) fn process_at(&mut self, stereo: &mut [f32], rate: u32, seconds: f64) {
        if !self.active() || rate == 0 {
            return;
        }
        if rate != self.rate {
            self.rate = rate;
            self.step = 1.0 / (0.015 * rate as f32);
            self.bass = LowPass::new(110.0, rate as f32);
            self.treble = LowPass::new(7500.0, rate as f32);
        }
        let start = (seconds * rate as f64).round() as u64;
        for (i, pair) in stereo.chunks_exact_mut(2).enumerate() {
            self.amount += (self.target - self.amount).clamp(-self.step, self.step);
            if self.amount == 0.0 {
                self.flush();
                break;
            }
            let mid = (pair[0] + pair[1]) * 0.5;
            let cut = self.amount * (self.treble.process(mid) - self.bass.process(mid));
            if let Some(vocal) = self.stem.as_ref().and_then(|s| s.sample(start + i as u64)) {
                // Linear crossfade of correlated cuts over 150 ms, independent of the slider.
                self.blend = (self.blend + self.step * 0.1).min(1.);
                for channel in 0..2 {
                    pair[channel] -= cut + self.blend * (self.amount * vocal[channel] - cut);
                }
            } else {
                self.blend = 0.;
                pair[0] -= cut;
                pair[1] -= cut;
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn response(rate: u32, hz: f32, amount: f32) -> f32 {
        let mut effect = Karaoke::default();
        effect.set_reduction(amount);
        let mut pcm: Vec<_> = (0..rate / 5)
            .flat_map(|i| {
                let sample = (std::f32::consts::TAU * hz * i as f32 / rate as f32).sin();
                [sample + 0.125, sample - 0.125]
            })
            .collect();
        for block in pcm.chunks_mut(512) {
            effect.process_at(block, rate, 0.);
        }
        let mut energy = 0.0;
        let steady = &pcm[pcm.len() / 2..];
        for pair in steady.chunks_exact(2) {
            assert!((pair[0] - pair[1] - 0.25).abs() < 1e-6);
            energy += (pair[0] + pair[1]).powi(2);
        }
        (energy / steady.len() as f32).sqrt()
    }

    #[test]
    fn center_cut_tracks_slider_and_preserves_bass_and_side() {
        for rate in [44100, 48000, 96000, 192000] {
            assert!(response(rate, 900.0, 1.0) < 0.05);
            assert!((0.49..0.54).contains(&response(rate, 900.0, 0.5)));
            assert!(response(rate, 40.0, 1.0) > 0.9);
            assert!(response(rate, 16000.0, 1.0) > 0.9);
        }
    }

    #[test]
    fn glide_returns_to_exact_bypass_and_flush_clears_history() {
        let mut effect = Karaoke::default();
        let mut pcm = [0.4; 2048];
        effect.process_at(&mut pcm, 48000, 0.);
        assert_eq!(pcm, [0.4; 2048]);
        effect.set_reduction(2.0);
        effect.process_at(&mut pcm, 48000, 0.);
        assert!((pcm[0] - 0.4).abs() < 0.001);
        assert_eq!(effect.amount, 1.0);
        effect.flush();
        let mut silence = [0.0; 512];
        effect.process_at(&mut silence, 48000, 0.);
        assert_eq!(silence, [0.0; 512]);
        effect.set_reduction(f32::NAN);
        effect.process_at(&mut pcm, 44100, 0.);
        assert!(!effect.active());
        let original = pcm;
        effect.process_at(&mut pcm, 44100, 0.);
        assert_eq!(pcm, original);
    }

    #[test]
    fn ai_blends_on_the_source_clock_and_returns_to_dry() {
        let mut effect = Karaoke::default();
        effect.set_reduction(0.5);
        effect.flush();
        let mut vocals = vec![0; 44100 * 4];
        for frame in vocals[88200..].chunks_exact_mut(2) {
            frame.copy_from_slice(&[16384, -16384]);
        }
        effect.attach(Arc::new(KaraokeStem {
            source: String::new(),
            source_rate: 48000,
            rate: 44100,
            vocals,
        }));
        let mut pcm = vec![0.; 19200];
        effect.process_at(&mut pcm, 48000, 1.);
        assert!(pcm[0].abs() < 0.001);
        assert!((pcm[19198] + 0.25).abs() < 0.001);
        assert!((pcm[19199] - 0.25).abs() < 0.001);
        effect.flush();
        let mut intro = [0.; 512];
        effect.process_at(&mut intro, 48000, 0.);
        assert_eq!(intro, [0.; 512]);
        effect.set_reduction(0.);
        pcm.fill(0.125);
        effect.process_at(&mut pcm, 48000, 1.);
        assert!(pcm[2000..].iter().all(|x| *x == 0.125));
    }
}
