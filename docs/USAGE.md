# Optional usage statistics

BitChord asks once on iPhone and iPad. Declining has no effect on playback. To change your decision, open Settings → Your Data & Backup → Share usage statistics. Opting out cancels pending work, removes local period IDs and stops future reports. It cannot retract reports already processed. This choice is local, excluded from backups and separate from developer mode.

If enabled, BitChord sends one small HTTPS report per active UTC day to the maintainer’s self-hosted collector. Failed reports may be retried on later active checks. The network necessarily exposes the connecting IP to the server, but the collector does not log it. The developer receives:

- App version, build number and distribution channel, iOS major version, iPhone or iPad, first participation and participation in the prior ISO week.
- Whether AutoMix, Live Lyrics and add-ons are enabled, plus Wi-Fi and cellular quality presets. The app checks the local source registry even if the Sources screen was never opened. An unavailable status is reported separately. Updating the app after a successful report does not trigger a second report that day.
- The preceding UTC day's approximate playback duration band (none, under 30 minutes, 30–59, 60–119, 120 or more, or unknown).
- Independently generated random daily, weekly and monthly IDs for deduplication. They rotate at calendar boundaries and expire on the server after 2, 8 and 32 UTC days respectively. Expired rows are swept every 15 minutes.

The server keeps aggregate counts indefinitely. These are participating installations, not verified people. No account identifiers, song or artist names, listening history files, searches, add-on URLs, diagnostics, advertising identifiers or audio are submitted. For questions, contact the maintainer via the repository without posting personal details.
