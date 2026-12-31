//! Per-deck, source-time estimates. Only a bounded set of intervals is retained.
use std::sync::Arc;

#[derive(uniffi::Object)]
pub struct KaraokeStem {
    pub(crate) source: String,
    pub(crate) source_rate: u32,
    pub(crate) start: f64,
    pub(crate) parts: Vec<Vec<i16>>,
}

#[uniffi::export]
impl KaraokeStem {
    pub fn end_time(&self) -> f64 {
        self.start + self.parts[0].len() as f64 / 88200.
    }
}

impl KaraokeStem {
    fn cut(&self, time: f64, amount: [f32; 4]) -> [f32; 2] {
        let pos = (time - self.start) * 44100.;
        let i = pos as usize * 2;
        let t = pos.fract() as f32;
        let mut result = [0.; 2];
        for (s, part) in self.parts.iter().enumerate() {
            let gain = amount[if self.parts.len() == 1 { 3 } else { s }] / 32767.;
            if gain == 0. {
                continue;
            }
            if let Some(pair) = part.get(i..i + 2) {
                let next = part.get(i + 2..i + 4).unwrap_or(pair);
                for ch in 0..2 {
                    result[ch] += gain * (pair[ch] as f32 + t * (next[ch] as f32 - pair[ch] as f32))
                }
            }
        }
        result
    }
}

#[derive(Default)]
pub(crate) struct Karaoke {
    windows: Vec<Arc<KaraokeStem>>,
    target: [f32; 4],
    amount: [f32; 4],
}
impl Karaoke {
    pub(crate) fn set_reduction(&mut self, value: [f32; 4]) {
        self.target = value
    }
    pub(crate) fn active(&self) -> bool {
        !self.windows.is_empty() && (self.target != [0.; 4] || self.amount != [0.; 4])
    }
    pub(crate) fn flush(&mut self) {
        self.amount = [0.; 4]
    }
    pub(crate) fn attach(&mut self, stem: Arc<KaraokeStem>) {
        self.windows
            .retain(|w| w.parts.len() == stem.parts.len() && w.start != stem.start);
        if self.windows.len() == 3 {
            self.windows.remove(0);
        }
        self.windows.push(stem);
    }
    pub(crate) fn process_at(&mut self, stereo: &mut [f32], rate: u32, seconds: f64) {
        let step = 1. / (rate as f32 * 0.025);
        for (n, pair) in stereo.chunks_exact_mut(2).enumerate() {
            let time = seconds + n as f64 / rate as f64;
            let mut found = self
                .windows
                .iter()
                .filter(|w| time >= w.start && time < w.end_time());
            let Some(first) = found.next() else {
                self.flush();
                continue;
            };
            for (a, t) in self.amount.iter_mut().zip(self.target) {
                *a += (t - *a).clamp(-step, step)
            }
            let (cut, gain) = if let Some(second) = found.next() {
                let (a, b) = if first.start < second.start {
                    (first, second)
                } else {
                    (second, first)
                };
                let t = ((time - b.start) / (a.end_time() - b.start)) as f32;
                let x = a.cut(time, self.amount);
                let y = b.cut(time, self.amount);
                (std::array::from_fn(|i| x[i] + t * (y[i] - x[i])), 1.)
            } else {
                let edge = (first.end_time() - time).min(if first.start == 0. {
                    1.
                } else {
                    time - first.start
                });
                let adjacent = self.windows.iter().any(|w| {
                    w.start != first.start
                        && w.start < first.end_time()
                        && w.end_time() > first.start
                        && (w.start - time).abs().min((w.end_time() - time).abs()) < 0.6
                });
                (
                    first.cut(time, self.amount),
                    if adjacent {
                        1.
                    } else {
                        (edge * 40.).min(1.) as f32
                    },
                )
            };
            for ch in 0..2 {
                pair[ch] -= cut[ch] * gain
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn mix_respects_boundaries_and_part_order() {
        let mut k = Karaoke::default();
        k.set_reduction([0., 0., 0., 1.]);
        let mut dry = vec![1.; 88200];
        k.process_at(&mut dry, 44100, 0.);
        assert!(dry.iter().all(|&v| v == 1.));
        for start in [0., 0.5, 1., 1.5] {
            k.attach(Arc::new(KaraokeStem {
                source: "fixture".into(),
                source_rate: 44100,
                start,
                parts: vec![
                    vec![0; 88200],
                    vec![0; 88200],
                    vec![0; 88200],
                    vec![16384; 88200],
                ],
            }));
        }
        assert_eq!(k.windows.len(), 3);
        k.process_at(&mut dry, 44100, 1.);
        assert!(dry[3000..].iter().all(|v| (v - 0.5).abs() < 0.001));
        k.set_reduction([1., 0., 0., 0.]);
        dry.fill(1.);
        k.process_at(&mut dry, 44100, 3.);
        assert_eq!(dry[0], 1.);
    }
}
