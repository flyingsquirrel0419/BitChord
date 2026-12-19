# BitChord repository rules

These rules apply to all features, fixes, documentation and release work in this repository.
Follow [CONTRIBUTING.md](CONTRIBUTING.md) for contributor guidance and
[APPLE_RELEASES.md](APPLE_RELEASES.md) for Apple packaging and publication.

## Communication

- Communicate with the maintainer in Korean unless they request another language.
- Write GitHub PR titles, descriptions, review comments, commit messages and release notes in English.
- Report completed work, checks, limitations and outstanding device tests in Korean. Link the relevant PRs, workflow run and release when available.

## App implementation language

- English is the default implementation and fallback language for BitChord. Write source code, comments, UI strings, accessibility labels, widget copy, diagnostic events, performance summaries, report headings, errors and test fixtures in English.
- Keep the project development language and string catalog source language set to English. Use English source strings for new features. A Korean conversation does not request Korean app strings or translations.
- Add translations only when requested, in the appropriate localization resources. Preserve existing translations, user language choices and user-provided content.
- Before publishing a PR or building an integrated preview, review new strings and the localization diff. Check that the app and extension use English defaults.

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
