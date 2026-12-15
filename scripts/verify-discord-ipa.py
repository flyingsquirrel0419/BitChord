"""Reject an SDK build that lost its framework or the original app URL scheme."""
import plistlib
import sys
import zipfile

with zipfile.ZipFile(sys.argv[1]) as archive:
    root = "Payload/BitChord.app/"
    info = plistlib.loads(archive.read(root + "Info.plist"))
    schemes = {scheme for entry in info["CFBundleURLTypes"] for scheme in entry["CFBundleURLSchemes"]}
    if not {"bitchord", "discord-1582260861999906929"} <= schemes:
        raise SystemExit("Missing BitChord or Discord callback scheme")
    if "discord" not in info["LSApplicationQueriesSchemes"]:
        raise SystemExit("Missing Discord app query scheme")
    binary = root + "Frameworks/discord_partner_sdk.framework/discord_partner_sdk"
    if not archive.getinfo(binary).file_size:
        raise SystemExit("Empty Discord SDK")
    if b"discord_partner_sdk.framework/discord_partner_sdk" not in archive.read(root + "BitChord"):
        raise SystemExit("Discord SDK not linked")
