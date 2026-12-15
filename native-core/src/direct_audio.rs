//! A bounded, opt-in tap on this engine's output only. The callback copies
//! stereo frames into a preallocated SPSC ring. Encoding runs on the reader.
use opusic_sys as opus;
use rtrb::{Consumer, Producer, RingBuffer};
use std::sync::{
    atomic::{AtomicU64, Ordering},
    Arc, Mutex,
};

const RATE: usize = 48000;
const FRAMES: usize = 1920; // one 40 ms Opus packet

#[derive(Default)]
pub(crate) struct DirectAudio {
    generation: Arc<AtomicU64>,
    reader: Mutex<Option<Reader>>,
    decoder: Mutex<Vec<u64>>,
}

pub(crate) struct Tap {
    generation: Arc<AtomicU64>,
    queue: Producer<(u64, [f32; 2])>,
    channels: usize,
}
impl Tap {
    pub fn capture(&mut self, data: &[f32]) {
        let id = self.generation.load(Ordering::Acquire);
        if id & 1 == 0 {
            return;
        }
        for frame in data.chunks_exact(self.channels) {
            let stereo = [frame[0], frame.get(1).copied().unwrap_or(frame[0])];
            if self.queue.push((id, stereo)).is_err() {
                break;
            }
        }
    }
}

struct Reader {
    queue: Consumer<(u64, [f32; 2])>,
    rate: usize,
    pcm: Vec<f32>,
    phase: usize,
    prev: [f32; 2],
    encoder: Vec<u64>,
}

impl DirectAudio {
    pub fn tap(&self, rate: u32, channels: usize) -> Tap {
        let (queue, rx) = RingBuffer::new((rate as usize / 4).max(1));
        *self.reader.lock().unwrap() = Some(Reader {
            queue: rx,
            rate: (rate as usize).max(1),
            phase: 0,
            prev: [0.; 2],
            pcm: Vec::with_capacity(FRAMES * 2 + 32),
            encoder: vec![],
        });
        Tap {
            generation: self.generation.clone(),
            queue,
            channels: channels.max(1),
        }
    }

    pub fn enable(&self, enabled: bool) {
        let mut guard = self.reader.lock().unwrap();
        let id = self.generation.load(Ordering::Relaxed);
        if (id & 1 != 0) == enabled {
            return;
        }
        self.generation.store(id.wrapping_add(1), Ordering::Release);
        if let Some(r) = guard.as_mut() {
            r.pcm.clear();
            r.phase = 0;
            r.prev = [0.; 2];
            r.encoder.clear();
            while r.queue.pop().is_ok() {}
        }
    }

    pub fn packet(&self) -> Vec<u8> {
        let mut guard = self.reader.lock().unwrap();
        let id = self.generation.load(Ordering::Acquire);
        if id & 1 == 0 {
            return vec![];
        }
        let Some(r) = guard.as_mut() else {
            return vec![];
        };
        while r.pcm.len() < FRAMES * 2 {
            let Ok((epoch, next)) = r.queue.pop() else {
                return vec![];
            };
            if epoch != id {
                continue;
            }
            while r.phase < RATE {
                let alpha = r.phase as f32 / RATE as f32;
                for (a, b) in r.prev.iter().zip(next) {
                    r.pcm.push(a + (b - a) * alpha);
                }
                r.phase += r.rate;
            }
            r.phase -= RATE;
            r.prev = next;
        }
        let mut buf = vec![0u8; 2400];
        // Opus supports caller-allocated, 8-byte aligned state. The vectors
        // stay exclusively borrowed under the mutex for each synchronous call.
        let bytes = unsafe {
            if r.encoder.is_empty() {
                let size = opus::opus_encoder_get_size(2);
                if size <= 0 {
                    return vec![];
                }
                r.encoder.resize((size as usize).div_ceil(8), 0);
                if opus::opus_encoder_init(
                    r.encoder.as_mut_ptr().cast(),
                    48000,
                    2,
                    opus::OPUS_APPLICATION_AUDIO,
                ) != 0
                {
                    r.encoder.clear();
                    return vec![];
                }
            }
            opus::opus_encode_float(
                r.encoder.as_mut_ptr().cast(),
                r.pcm.as_ptr(),
                FRAMES as i32,
                buf.as_mut_ptr(),
                buf.len() as i32,
            )
        };
        r.pcm.drain(..FRAMES * 2);
        buf.truncate(bytes.max(0) as usize);
        buf
    }

    pub fn decode(&self, packet: &[u8]) -> Vec<u8> {
        let mut decoder = self.decoder.lock().unwrap();
        if packet.is_empty() {
            decoder.clear();
            return vec![];
        }
        if packet.len() > 2400 {
            return vec![];
        }
        let mut pcm = [0f32; FRAMES * 2];
        // Same owned, aligned storage as the encoder. libopus limits output
        // to FRAMES samples per channel, even for an invalid incoming packet.
        let frames = unsafe {
            if decoder.is_empty() {
                let size = opus::opus_decoder_get_size(2);
                if size <= 0 {
                    return vec![];
                }
                decoder.resize((size as usize).div_ceil(8), 0);
                if opus::opus_decoder_init(decoder.as_mut_ptr().cast(), 48000, 2) != 0 {
                    decoder.clear();
                    return vec![];
                }
            }
            opus::opus_decode_float(
                decoder.as_mut_ptr().cast(),
                packet.as_ptr(),
                packet.len() as i32,
                pcm.as_mut_ptr(),
                FRAMES as i32,
                0,
            )
        };
        if frames != FRAMES as i32 {
            return vec![];
        }
        pcm.iter()
            .flat_map(|v| v.clamp(-1., 1.).to_le_bytes())
            .collect()
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn direct_audio_round_trip_and_session_isolation() {
        let audio = DirectAudio::default();
        for rate in [44100, 48000, 96000] {
            let mut tap = audio.tap(rate, 2);
            let pcm: Vec<f32> = (0..rate / 25)
                .flat_map(|i| {
                    let s = (i as f32 * 440. * std::f32::consts::TAU / rate as f32).sin() * 0.5;
                    [s, -s]
                })
                .collect();
            tap.capture(&pcm);
            assert!(audio.packet().is_empty());
            audio.enable(true);
            tap.capture(&pcm);
            let packet = audio.packet();
            assert!(!packet.is_empty());
            let data = audio.decode(&packet);
            assert_eq!(data.len(), FRAMES * 8);
            assert!(data
                .chunks_exact(4)
                .any(|c| f32::from_le_bytes(c.try_into().unwrap()).abs() > 0.15));
            tap.capture(&pcm);
            audio.enable(false);
            audio.enable(true);
            assert!(audio.packet().is_empty());
            audio.enable(false);
        }
        assert!(audio.decode(&[0; 2401]).is_empty());
    }
}
