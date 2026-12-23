//! Stereo center reduction. Two bilinear one-pole filters isolate the vocal
//! band of the mid signal without delaying the side signal.
#[derive(Default)]
pub(crate) struct Karaoke {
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

    pub(crate) fn process(&mut self, stereo: &mut [f32], rate: u32) {
        if !self.active() || rate == 0 {
            return;
        }
        if rate != self.rate {
            self.rate = rate;
            self.step = 1.0 / (0.015 * rate as f32);
            self.bass = LowPass::new(110.0, rate as f32);
            self.treble = LowPass::new(7500.0, rate as f32);
        }
        for pair in stereo.chunks_exact_mut(2) {
            self.amount += (self.target - self.amount).clamp(-self.step, self.step);
            if self.amount == 0.0 {
                self.flush();
                break;
            }
            let mid = (pair[0] + pair[1]) * 0.5;
            let cut = self.amount * (self.treble.process(mid) - self.bass.process(mid));
            pair[0] -= cut;
            pair[1] -= cut;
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
            effect.process(block, rate);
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
        effect.process(&mut pcm, 48000);
        assert_eq!(pcm, [0.4; 2048]);
        effect.set_reduction(2.0);
        effect.process(&mut pcm, 48000);
        assert!((pcm[0] - 0.4).abs() < 0.001);
        assert_eq!(effect.amount, 1.0);
        effect.flush();
        let mut silence = [0.0; 512];
        effect.process(&mut silence, 48000);
        assert_eq!(silence, [0.0; 512]);
        effect.set_reduction(f32::NAN);
        effect.process(&mut pcm, 44100);
        assert!(!effect.active());
        let original = pcm;
        effect.process(&mut pcm, 44100);
        assert_eq!(pcm, original);
    }
}
