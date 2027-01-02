#!/usr/bin/env python3
"""Audit app catalog coverage and protect substitution arguments across locales."""
import json
import re
from pathlib import Path

app = Path(__file__).resolve().parents[1] / "AppleApp"
catalog = json.loads((app / "Resources/Localization/Localizable.xcstrings").read_text())
project = (app / "project.yml").read_text()
regions = set(re.search(r"knownRegions: \[(.+?)\]", project)[1].split(", "))
assert catalog["sourceLanguage"] == "en" and "developmentLanguage: en" in project
strings = catalog["strings"]
required = {
    "Text size", "Alignment", "Text color", "Small", "Medium", "Large", "Leading", "Center", "Trailing", "White", "Mint", "Gold",
    "Reorder", "Song transition", "Use playback settings", "Let song finish", "Silent gap", "Crossfade",
    "Work Out Genres", "Genre sources", "Top genres", "No API key needed", "Requires a Last.fm API key",
    "Replay reads local tags first. For missing genres, it sends artist names to the services you enable, in order.",
    "Return to current line",
    "Songs added to the queue.",
    "Update the shared player to queue collections.",
    "This collection is too large to queue at once.",

    "App Language", "Follows system unless you pick one", "System", "Settings",
    "Home", "Explore", "Library", "Search", "Search settings", "Playlists",
    "Songs", "Artists", "Albums", "Downloads", "History", "Play", "Pause",
    "Queue", "Previous", "Next", "Sources", "Account & Integrations",
    "Sound & Quality", "Downloads & Storage", "Playback", "Appearance",
    "Your Data & Backup", "Advanced Options", "About & Updates", "Diagnostics",
    "General Logs", "Developer Mode", "Performance Monitoring", "Enable",
    "Enable Developer Mode?", "Delete saved logs?", "Cancel", "Clear", "Done",
}
required.update(["Up next", "Speaker", "Headphones", "USB Audio", "Receiver", "Output", "Settings exported",
                 "Settings and listening history, as one JSON file", "Speed Dial", "Now Playing", "Lyrics", "Edit", "Add"])
required.update(key for key in strings if key.startswith(("Playback errors,", "Developer reports include", "Records track identifiers")))
required.update(['Nothing queued', 'Shared storage unavailable', 'Ready to play', 'Paused', 'Open BitChord to refresh lyrics', 'Now-playing state, transport controls, and a tap back into the player.', 'BitChord Transport', 'This control is unavailable.', 'Play or pause', 'Playing'])
assert project.count("- path: Resources/Localization") == 2
for channel in ["General", "Developer"]:
    required.update([f"Export {channel} Report", f"Share {channel} Report", f"Clear {channel} Logs"])

required.update(['Share usage statistics', 'Help improve BitChord with one daily report. No songs, accounts or logs.', 'App version, build number and channel, iOS, device type, first participation and weekly returns.', 'AutoMix, Live Lyrics, add-ons, quality settings and yesterday’s playback time range.', 'Random IDs expire after 2, 8 and 32 days. We keep totals, not IP addresses. Turn sharing off in Settings.', 'Don’t share'])

required.update(['Usage statistics', 'ID rotation never counts as a new participant. Reinstalling or opting in again can.'])

def arguments(text):
    tokens = re.findall(r"%(?:(\d+)\$)?(lld|d|@|%)", text)
    args = [(int(pos or i), kind) for i, (pos, kind) in enumerate(tokens, 1)]
    return sorted(args), sorted(re.findall(r"\{\w+\}", text))

coverage = {region: set() for region in regions}
for key, entry in strings.items():
    for region, translation in entry.get("localizations", {}).items():
        value = translation["stringUnit"]["value"]
        assert value.strip() and arguments(value) == arguments(key), (region, key, value)
        coverage[region].add(key)

for region in sorted(regions):
    missing = required - coverage[region]
    assert not missing, (region, missing)
    print(f"{region:7} {len(coverage[region]):4} explicit translations, {len(required)} required labels OK")
