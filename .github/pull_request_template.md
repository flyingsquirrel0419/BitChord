## What changed and why?

<!-- Name the user-visible behavior or the maintenance problem this fixes. -->

## Related issue

<!-- Use Fixes #123 if this resolves it; otherwise link the discussion or write “None”. -->

## Dependencies and compatibility

<!-- Link prerequisite PRs in review order and cite upstream commits if applicable. Explain how existing behavior and saved preferences were checked. -->

## Verification

<!-- List commands and results. For device checks, include the model, OS, BitChord build, and audio route where relevant. State what you did not test. -->

- Checks run:
- Physical-device results:
- Not tested:

## Screenshots or recording

<!-- Add before/after captures for visible changes. Remove private data. Delete this section if it does not apply. -->

- [ ] I updated relevant docs or release notes, or they are not needed.
- [ ] I kept credentials, private URLs, and personal diagnostics out of the diff and attachments.

Mark inapplicable checks N/A and explain skipped checks.

## Localization

- [ ] I kept English as the source and fallback language and translated every new or changed user-facing string into all supported locales, including regional variants.
- [ ] I checked placeholders, plurals, accessibility labels and the affected app and extension resources. I linked any companion translation PR.
- [ ] I reported locale coverage, switching and relaunch checks, layout checks including right-to-left text, and any untested cases.

## Diagnostics and regression checks

- [ ] Log key success, failure and recovery paths for new features. Time potentially slow operations.
- [ ] Record automatic retry counts and termination reasons. Deduplicate or aggregate repeated events.
- [ ] Keep file writes, performance measurements and expensive string work out of audio render callbacks.
- [ ] Avoid unnecessary string construction and measurement when developer mode is off.
- [ ] For fixes, document reproduction conditions, cause, change and verification results.
- [ ] For performance changes, compare before and after measurements where feasible.
- [ ] Check that general reports, clipboard and exports exclude developer-only details and that neither channel exposes credentials.
- [ ] Run `bash scripts/check-diagnostics.sh` when available. For diagnostics changes, report the same-device comparison in the Integrated iOS previews section of `AGENTS.md`.
- [ ] For preview integration, verify prior fixes, companion translations and the requested PR heads using the preview checklist in `APPLE_RELEASES.md`.
