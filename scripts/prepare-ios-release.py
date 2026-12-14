#!/usr/bin/env python3
"""Validate an unsigned IPA and prepare the iOS release manifest."""
import argparse
from datetime import date, datetime, timezone
import hashlib
import json
from pathlib import Path
import plistlib
import re
import zipfile

parser = argparse.ArgumentParser()
parser.add_argument('--version', required=True)
parser.add_argument('--output-dir', required=True, type=Path)
parser.add_argument('--stable-repository', help='GitHub owner/repo for stable sideloading feeds')
parser.add_argument('--release-notes', type=Path, help='Override the versioned Markdown release notes')
parser.add_argument('--release-date', type=date.fromisoformat, default=datetime.now(timezone.utc).date())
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

# Keep the subscription URL stable but pin each download to its exact release.
if args.stable_repository:
    repo = args.stable_repository
    if not re.fullmatch(r'[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+', repo):
        raise SystemExit('Expected a GitHub owner/repository')
    if not re.fullmatch(r'\d+\.\d+\.\d+', version) or ipa.name != f'BitChord-{version}-build{build}-ios-unsigned.ipa':
        raise SystemExit('Stable IPA filename must match its version and build')
    notes_path = args.release_notes or Path(__file__).resolve().parents[1] / 'release-notes' / f'{version}.md'
    notes = notes_path.read_text(encoding='utf-8').strip()
    if not notes:
        raise SystemExit('Stable release notes must not be empty')
    home = f'https://github.com/{repo}'
    icon = f'https://raw.githubusercontent.com/{repo}/main/artwork/readme/icon.png'
    download = f'{home}/releases/download/v{version}/{ipa.name}'
    size = ipa.stat().st_size
    published = args.release_date.isoformat()
    permissions = {key: value for key, value in info.items() if key.endswith('UsageDescription')}
    release = dict(version=version, buildVersion=build, date=published, downloadURL=download,
                   size=size, minOSVersion=info['MinimumOSVersion'], sha256=digest,
                   localizedDescription=notes)
    app = dict(
        name='BitChord', bundleIdentifier=info['CFBundleIdentifier'], developerName=repo.split('/')[0],
        localizedDescription='Play YouTube Music, local files and WebDAV libraries on iPhone and iPad. '
                             'Includes AutoMix, synced lyrics and offline playback.',
        iconURL=icon, category='music', versions=[release], appPermissions=dict(privacy=permissions),
        # Older readers look for the latest version directly on the app.
        version=version, versionDate=published, versionDescription=notes, downloadURL=download, size=size,
    )
    # One app identity and one release, even when a reader imports both aliases.
    for filename in ('source.json', 'flarestore.json'):
        feed = dict(name='BitChord', identifier=app['bundleIdentifier'] + '.source',
                    sourceURL=f'{home}/releases/latest/download/{filename}',
                    website=home, iconURL=icon, apps=[app], news=[])
        (args.output_dir / filename).write_text(json.dumps(feed, indent=2) + '\n')
