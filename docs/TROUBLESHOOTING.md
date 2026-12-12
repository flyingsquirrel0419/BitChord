# Troubleshooting

[Documentation](README.md) · [Report an issue](https://github.com/flyingsquirrel0419/BitChord/issues/new/choose)

Start by recording the BitChord **version and build**, the device model, and the OS version. If updating, also record the previous build that worked. Avoid deleting the app while investigating: that can remove locally stored data.

| Symptom | First check |
| --- | --- |
| IPA does not install | Confirm iOS/iPadOS 18+, the exact release asset, and the signing tool’s error. For an update, keep the signing identity and installed bundle identifier consistent with the old installation. [Install guide](../README.md#install) |
| Local files work but an online source fails | Check whether the issue is limited to one source or track. Note whether search, selection, or playback fails first. Never paste the session or signed stream URL. |
| Add-on test passes but a track never upgrades | Try one track and inspect **Audio Pipeline**. Record the source codec and what the app reports at playback time. For an expired provider link, see [optional renewal](../ADDON_REFRESH.md). |
| Track transitions sound wrong | Use the same two tracks and route with a fixed crossfade, then with AutoMix. Note the transition timestamp. [Playback modes](PLAYBACK.md) |
| No Lock Screen or Control Center controls | Check on a real device while playing. Record the audio route and whether **Mix with Other Audio** is enabled. [System control check](PLAYBACK.md#check-system-controls-on-the-device) |
| No synced lyrics | Check a second track. Timing depends on the lyrics source and can be missing even when plain lyrics are available. |

## Share only the relevant diagnostics

In the app, search Settings for **Diagnostic Reports** and reproduce the problem once before exporting. Paste only the relevant, reviewed excerpt. Remove cookies, tokens, account identifiers, private hostnames and paths, WebDAV login details, and complete add-on, renewal, or signed stream URLs. A short screen recording is useful for a visual bug if it does not expose personal information.

If the report concerns a vulnerability or could reveal another person’s data, follow the [security policy](../SECURITY.md) instead of opening a public issue.
