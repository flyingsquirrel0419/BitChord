# Contributing to BitChord

[Documentation](docs/README.md) · [Code of Conduct](CODE_OF_CONDUCT.md) · [Open an issue](https://github.com/flyingsquirrel0419/BitChord/issues/new/choose)

This repository tracks the independently maintained iPhone and iPad release line. Keep reports and pull requests about these builds here. Credit the original project when a change or discussion comes from upstream.

## Before opening a pull request

Read the [repository rules](AGENTS.md) and use the [PR template](.github/pull_request_template.md). Write commits and GitHub contributions in English.

1. Search existing issues, open PRs and recent releases. Continue related work on the existing PR branch when possible.
2. For a large feature, describe the user problem and expected behavior in an issue first. Small fixes and docs improvements can go straight to a PR.
3. Start independent PRs from this repository’s latest `main`. Target the prerequisite branch for dependent PRs and explain review order. Update affected docs. Preserve attribution, source notices, and license headers.
4. In the PR, say what changed and how you verified it. Add screenshots for visible changes and report any checks you could not run.

Use [Build from source](docs/BUILD.md) to set up a Mac checkout and [Architecture](docs/ARCHITECTURE.md) to find the relevant layer.

Include translations for every supported locale and regional variant with each UI change. Follow the [localization checks](AGENTS.md#english-source-and-localization) and [diagnostic safeguards](AGENTS.md#diagnostics-and-performance). Use the [preview checklist](APPLE_RELEASES.md#integrate-an-ios-preview) for release integration.

## Verify your changes

| Change | Suggested check |
| --- | --- |
| Documentation | Preview changed Markdown and verify relative links, anchors, and image paths. |
| Local track order | On macOS, run `bash scripts/check-local-library.sh`. |
| Now Playing lifecycle | On macOS, run `bash scripts/check-now-playing.sh`, then check Lock Screen pause and resume on a real device if system behavior changed. |
| Downloads | Build both Apple frameworks first; on macOS, run `bash scripts/check-downloads.sh` (uses a local fixture server). If app behavior changed, also verify an offline play after relaunch. |
| Audio transitions | Add or run a focused test for the modified planner/mixer behavior. On a real device, play the same authorized track pair and record mode, source, and output route. |

Build and simulator results do not verify physical-device audio routes, background playback, or signing. Use test accounts and self-authored or authorized sample audio. Avoid uploading private logs or provider credentials; see [Troubleshooting](docs/TROUBLESHOOTING.md#share-only-the-relevant-diagnostics).
