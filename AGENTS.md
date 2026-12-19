# BitChord development

Apply these rules to every feature and fix. Keep general diagnostics limited to
typed playback health and environment events. Keep detailed events local and
opt-in. Never log credentials, cookies or tokens. PCM capture needs separate consent.

## Diagnostics and regression checks

- [ ] Log key success, failure and recovery paths for new features. Time potentially slow operations.
- [ ] Record automatic retry counts and termination reasons. Deduplicate or aggregate repeated events.
- [ ] Keep file writes, performance measurements and expensive string work out of audio render callbacks.
- [ ] Avoid unnecessary string construction and measurement when developer mode is off.
- [ ] For fixes, document reproduction conditions, cause, change and verification results.
- [ ] For performance changes, compare before and after measurements where feasible.
