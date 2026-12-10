#!/usr/bin/env python3
"""Validate an unsigned IPA and prepare the iOS release manifest."""
import argparse
import hashlib
import json
from pathlib import Path
import plistlib
import re
import zipfile

parser = argparse.ArgumentParser()
parser.add_argument('--version', required=True)
parser.add_argument('--output-dir', required=True, type=Path)
args = parser.parse_args()
files = list(args.output_dir.glob(f'BitChord-{args.version}-build*-ios-unsigned.ipa'))
if len(files) != 1:
    raise SystemExit('Expected exactly one unsigned IPA')
ipa = files[0]
with zipfile.ZipFile(ipa) as archive:
    info = plistlib.loads(archive.read('Payload/BitChord.app/Info.plist'))
version = info.get('CFBundleShortVersionString')
build = str(info.get('CFBundleVersion', ''))
revision = info.get('BitChordRevision', '')
if (info.get('CFBundleIdentifier') != 'app.bitchord.BitChord' or version != args.version
        or not build.isdecimal() or int(build) <= 0 or not re.fullmatch(r'[a-fA-F0-9]{7,40}', revision)):
    raise SystemExit('IPA identity, version, build, or revision is invalid')
with ipa.open('rb') as stream:
    digest = hashlib.file_digest(stream, 'sha256').hexdigest()
artifact = dict(platform='ios', name=ipa.name, sha256=digest,
                minimumOS='iOS ' + info.get('MinimumOSVersion', '18.0'), installation='sign-and-install')
manifest = dict(schema=1, version=version, build=int(build), revision=revision, artifacts=[artifact])
(args.output_dir / 'release.json').write_text(json.dumps(manifest, indent=2) + '\n')
(args.output_dir / 'SHA256.txt').write_text(f'{digest}  {ipa.name}\n')
(args.output_dir / 'INSTALL.md').write_text(
    f'# BitChord {version} (build {build}) — iOS\n\n'
    f'Download {ipa.name}, sign it with your own signing app and identity, and install it. '
    f'Requires {artifact["minimumOS"]}. The IPA does not include a developer signature or provisioning profile.\n'
)
