# BitChord repository rules

These rules apply to all features, fixes, documentation and release work in this repository.
Follow [CONTRIBUTING.md](CONTRIBUTING.md) for contributor guidance and
[APPLE_RELEASES.md](APPLE_RELEASES.md) for Apple packaging and publication.

## Communication

- Communicate with the maintainer in Korean unless they request another language.
- Write GitHub PR titles, descriptions, review comments, commit messages and release notes in English.
- Report completed work, checks, limitations and outstanding device tests in Korean. Link the relevant PRs, workflow run and release when available.

## English source and localization

- Implement every feature in every supported language. Include translations for all new or changed user-facing text in the same work, without waiting for a separate translation request. If translations have their own PR, link it to the feature and integrate both before release.
- Keep English as the implementation, development, catalog source and fallback language. Write code, comments, source strings and test fixtures in English. Keep machine-readable keys, technical logs and diagnostic export fields stable in English.
- Use the current supported locales in `AppleApp/project.yml` and the app language picker. Reconcile mismatches and cover every locale, including regional variants. Adding a locale also requires updating the picker, project configuration, resources and tests.
- Use the appropriate target’s localization resources for screens, settings, search labels, dialogs, consent notices, errors, empty states, accessibility labels, widgets, Live Activities and App Intents. Keep user content, song titles and artist names intact. Preserve format arguments, plural rules and named placeholders.
- English fallback is a runtime safeguard. Missing translations and English copies used as placeholders count as unfinished work. Preserve saved language preferences and the System option.
- Before opening a PR or building a preview, compare the changed strings with every supported locale. Run `python3 scripts/check-localizations.py` and `bash scripts/check-app-language.sh` where available, extending coverage for the affected strings. Check live switching, relaunch, truncation and right-to-left layout. Report the checks run, any gaps and device checks still pending.

## Branches and pull requests

- Check the working tree and search open PRs and related issues before starting. Preserve unrelated changes.
- Keep each independently reviewable feature or fix in its own branch and PR. Continue an existing PR on its head branch when it covers the same work. A shared file alone does not make two tasks related.
- Start independent changes from the current upstream main branch. For dependent changes, target the prerequisite branch and describe the dependency and review order in the PR.
- Follow the PR template. Explain the user-visible change, include relevant checks and results, disclose skipped checks, and include screenshots for visible changes when available.
- For fixes, document reproduction conditions, cause, change and verification results. For performance changes, compare before and after measurements where feasible.
- Run focused automated tests for each PR. Preserve iPhone and iPad support and macOS compatibility in shared code. Keep attribution, licenses and affected documentation up to date.

## Diagnostics and performance

- Log key success, failure and recovery paths for new features. Time potentially slow operations. Record automatic retry counts and termination reasons. Deduplicate or aggregate repeated events.
- Always record only allowlisted playback health and environment fields in general logs. Keep track details, service activity, performance metrics and legacy mixed history developer-only, including clipboard and export paths.
- Keep developer mode off by default in every build. Persist explicit opt-in. Stop dedicated monitoring and avoid unnecessary string construction and measurement when disabled.
- Store diagnostics locally. Never upload them automatically or log credentials, cookies or tokens. Require separate consent for PCM capture.
- Keep at most five runs per channel, up to 2 MiB per general run and 5 MiB per developer run. Include general history and a performance summary in developer reports.
- Keep file writes, performance measurements and expensive string work out of audio render callbacks. Never request extra background execution time for monitoring.
- Run `bash scripts/check-diagnostics.sh` on branches containing the diagnostics suite. Use the relevant platform checks in CONTRIBUTING.md as well.

## Integrated iOS previews

- When the maintainer requests a prerelease, collect the requested changes on a separate release branch after preparing the feature PRs. Check the latest preview tag and build number, keep app and widget versions aligned, and update the English release notes.
- Run Release iOS on the integration branch in prerelease mode. Verify the workflow conclusion, tag, commit, prerelease status, IPA, checksum and installation files. Keep stable publication separate.
- For diagnostics changes, compare developer mode off and on using the same device and route. Include at least 30 minutes of background playback, AutoMix, Live Lyrics and repeated skips. Record CPU, memory, battery and audible gaps. Clearly identify any missing device evidence.
