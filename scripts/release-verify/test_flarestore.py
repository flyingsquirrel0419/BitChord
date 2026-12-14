import hashlib
import json
from pathlib import Path
import plistlib
import subprocess
import sys
import tempfile
import unittest
import zipfile


class FlareStoreTest(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)
        self.ipa = self.root / 'BitChord-1.2.3-build51-ios-unsigned.ipa'
        self.source = self.root / 'source.json'
        self.feed = self.root / 'flarestore.json'
        with zipfile.ZipFile(self.ipa, 'w') as archive:
            archive.writestr('Payload/BitChord.app/Info.plist', plistlib.dumps({
                'CFBundleIdentifier': 'app.bitchord.BitChord',
                'CFBundleShortVersionString': '1.2.3', 'CFBundleVersion': '51',
                'MinimumOSVersion': '18.1', 'BitChordRevision': 'abcde1234567',
                'NSMotionUsageDescription': 'Headphone motion',
            }))
        self.notes = self.root / '1.2.3.md'
        self.notes.write_text('## Changes\n\n- 가사 번역\n', encoding='utf-8')
        self.cmd = [sys.executable, str(Path(__file__).resolve().parents[1] / 'prepare-ios-release.py'),
                    '--version', '1.2.3', '--output-dir', str(self.root), '--release-notes', str(self.notes)]

    def test_stable_source_matches_package(self):
        subprocess.run(self.cmd + ['--stable-repository', 'example/BitChord',
                                  '--release-date', '2026-12-14'], check=True)
        feed = json.loads(self.feed.read_text())
        self.assertEqual(feed['sourceURL'], 'https://github.com/example/BitChord/releases/latest/download/flarestore.json')
        app, = feed['apps']
        version, = app['versions']
        self.assertEqual(app['bundleIdentifier'], 'app.bitchord.BitChord')
        self.assertEqual(app['appPermissions']['privacy'], {'NSMotionUsageDescription': 'Headphone motion'})
        self.assertEqual(version['localizedDescription'], self.notes.read_text(encoding='utf-8').strip())
        self.assertEqual(app['versionDescription'], version['localizedDescription'])
        self.assertNotEqual(app['localizedDescription'], app['versionDescription'])
        self.assertEqual(version['buildVersion'], '51')
        self.assertEqual(version['version'], '1.2.3')
        self.assertEqual(version['date'], '2026-12-14')
        self.assertEqual(version['minOSVersion'], '18.1')
        self.assertEqual(version['size'], self.ipa.stat().st_size)
        self.assertEqual(version['sha256'], hashlib.sha256(self.ipa.read_bytes()).hexdigest())
        self.assertEqual(version['downloadURL'], f'https://github.com/example/BitChord/releases/download/v1.2.3/{self.ipa.name}')
        for key in ['downloadURL', 'size', 'version']:
            self.assertEqual(app[key], version[key])

    def test_sideloading_source_tracks_the_same_release(self):
        subprocess.run(self.cmd + ['--stable-repository', 'example/BitChord'], check=True)
        source = json.loads(self.source.read_text())
        flarestore = json.loads(self.feed.read_text())
        self.assertEqual(source.pop('sourceURL'), 'https://github.com/example/BitChord/releases/latest/download/source.json')
        flarestore.pop('sourceURL')
        self.assertEqual(source, flarestore)

    def test_empty_notes_rejected_for_stable_feeds(self):
        self.notes.write_text('  ')
        result = subprocess.run(self.cmd + ['--stable-repository', 'example/BitChord'], capture_output=True)
        self.assertNotEqual(result.returncode, 0)
        self.assertFalse(self.source.exists())
        self.assertFalse(self.feed.exists())

    def test_no_feed_by_default(self):
        self.notes.unlink()
        subprocess.run(self.cmd, check=True)
        self.assertFalse(self.feed.exists())
        self.assertFalse(self.source.exists())

    def test_rejects_mismatched_build(self):
        self.ipa.rename(self.root / self.ipa.name.replace('build51', 'build52'))
        result = subprocess.run(self.cmd + ['--stable-repository', 'example/BitChord'], capture_output=True)
        self.assertNotEqual(result.returncode, 0)
        self.assertFalse(self.feed.exists())
        self.assertFalse(self.source.exists())


if __name__ == '__main__':
    unittest.main()
