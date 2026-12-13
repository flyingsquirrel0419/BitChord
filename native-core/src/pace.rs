//! Duty-cycle pacing for background analysis.
//!
//! A transition plan, the Music Understanding decode and the lyrics feed are
//! background work: their result is wanted minutes before it is used. Run flat
//! out, each held a whole core for seconds, and beside the interface and the
//! mixer that put the app past 100% in Activity Monitor at every track change.
//! Paced, the same work runs at a fraction of a core and finishes a little
//! later. Nothing it computes changes; only when it rests.
//!
//! Pacing is per thread and only where an analysis entry point arms it, so the
//! audio render thread, which decodes through the same code, never rests here.
//! Work the armed thread waits on elsewhere (a model run on the inference pool,
//! a Neural Engine call) counts too, because the budget is wall time.

use std::cell::Cell;
use std::sync::atomic::{AtomicBool, Ordering};
use std::time::{Duration, Instant};

static BACKGROUNDED: AtomicBool = AtomicBool::new(false);

pub(crate) fn set_backgrounded(value: bool) {
    BACKGROUNDED.store(value, Ordering::Relaxed);
}

pub(crate) fn backgrounded() -> bool {
    BACKGROUNDED.load(Ordering::Relaxed)
}

/// Work between checks before a rest is due. Short enough that a sampler
/// averaging over a second sees the duty cycle, not a burst.
const SLICE: Duration = Duration::from_millis(40);
/// One indivisible step (a model window) can run long; its rest is capped so
/// pacing never stalls an analysis for a noticeable stretch.
const LONGEST_REST: Duration = Duration::from_millis(400);

/// The share of a core background analysis outside a plan may use.
pub(crate) const BACKGROUND_DUTY: f64 = 0.6;

thread_local! {
    /// (duty, start of the current work slice) while armed on this thread.
    static STATE: Cell<Option<(f64, Instant)>> = const { Cell::new(None) };
}

/// Only analysis entry points arm this. Performance runs freely in the
/// foreground but stays registered for a mid-plan scene change.
pub(crate) struct Paced {
    previous: Option<(f64, Instant)>,
    _thread_bound: std::marker::PhantomData<std::rc::Rc<()>>,
}

impl Paced {
    pub(crate) fn arm(duty: Option<f64>) -> Self {
        let next = duty
            .filter(|d| d.is_finite() && *d > 0.0 && *d < 1.0)
            .unwrap_or(1.0);
        let next = Some((next, Instant::now()));
        let previous = STATE.with(|state| state.replace(next));
        Self {
            previous,
            _thread_bound: std::marker::PhantomData,
        }
    }
}

impl Drop for Paced {
    fn drop(&mut self) {
        STATE.with(|state| state.set(self.previous));
    }
}

/// Called from hot loops. Unarmed it is one thread-local read; armed, once a
/// slice of work has passed, it sleeps long enough to hold the duty cycle.
#[inline]
pub(crate) fn tick() {
    STATE.with(|state| {
        let Some((duty, start)) = state.get() else {
            return;
        };
        let background = backgrounded();
        if !background && duty == 1.0 {
            // Do not charge foreground work to the first background window.
            state.set(Some((duty, Instant::now())));
            return;
        }
        let worked = start.elapsed();
        if worked < SLICE {
            return;
        }
        let rest = rest_for(worked, duty, background);
        std::thread::sleep(rest);
        state.set(Some((duty, Instant::now())));
    });
}

fn rest_for(worked: Duration, duty: f64, background: bool) -> Duration {
    // Inference windows can exceed 400 ms. Allow enough rest between
    // windows to leave CPU for the mixer even in Performance mode.
    let (share, cap) = if background {
        (duty.min(0.30), Duration::from_secs(2))
    } else {
        (duty, LONGEST_REST)
    };
    worked.mul_f64((1.0 - share) / share).min(cap)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn unarmed_threads_never_rest() {
        let start = Instant::now();
        for _ in 0..100_000 {
            tick();
        }
        assert!(start.elapsed() < Duration::from_millis(50));
    }

    #[test]
    fn armed_work_rests_to_its_duty_and_disarms_on_drop() {
        let busy = |until: Instant| while Instant::now() < until {};
        {
            let _paced = Paced::arm(Some(0.5));
            let start = Instant::now();
            let mut worked = Duration::ZERO;
            while worked < Duration::from_millis(200) {
                let step = Instant::now();
                busy(step + Duration::from_millis(5));
                worked += step.elapsed();
                tick();
            }
            let wall = start.elapsed();
            // Half duty: about as long resting as working.
            assert!(wall >= Duration::from_millis(330), "{wall:?}");
        }
        assert!(STATE.with(|s| s.get()).is_none());
    }

    #[test]
    fn performance_tracks_scene_changes_without_pacing_foreground() {
        let _paced = Paced::arm(None);
        let duty = STATE.with(|s| s.get().unwrap().0);
        let window = Duration::from_millis(300);
        assert_eq!(rest_for(window, duty, false), Duration::ZERO);
        assert_eq!(rest_for(window, duty, true), Duration::from_millis(700));
        assert_eq!(rest_for(window, 0.6, true), Duration::from_millis(700));
        assert_eq!(
            rest_for(Duration::from_secs(10), duty, true),
            Duration::from_secs(2)
        );
    }
}
