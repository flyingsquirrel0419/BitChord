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
info = json.loads((app / "Resources/Privacy/InfoPlist.xcstrings").read_text())
notice = info["strings"]["NSLocalNetworkUsageDescription"]["localizations"]
assert set(notice) == regions and all(value["stringUnit"]["value"].strip() for value in notice.values())
assert "NSLocalNetworkUsageDescription: " + notice["en"]["stringUnit"]["value"] in project
required = {
    "Work Out Genres", "Genre sources", "Top genres", "No API key needed", "Requires a Last.fm API key",
    "Replay reads local tags first. For missing genres, it sends artist names to the services you enable, in order.",
    "Karaoke", "Original vocals", "Vocal reduction", "AI vocal reduction", "Stereo reduction", "Stereo · Preparing AI",
    "Pitch", "Speed", "Reset", "Get the Open-Unmix vocal model",
    "AI runs on this device for complete files up to 10 minutes. Stereo reduction may also soften centered instruments.",
    "Play on PC", "Pair if codes match", "Forget paired PC", "Disconnect", "Retry",
    "Open BitChord Connect on a PC on the same Wi-Fi network.",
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
required.update(key for key in strings if key.startswith(("Playback errors,", "Developer reports include", "Records track identifiers")))
required.update(['Nothing queued', 'Shared storage unavailable', 'Ready to play', 'Paused', 'Open BitChord to refresh lyrics', 'Now-playing state, transport controls, and a tap back into the player.', 'BitChord Transport', 'This control is unavailable.', 'Play or pause', 'Playing'])
assert project.count("- path: Resources/Localization") == 2
for channel in ["General", "Developer"]:
    required.update([f"Export {channel} Report", f"Share {channel} Report", f"Clear {channel} Logs"])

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
