"""Check that a stable manifest drives all published website download links."""
from pathlib import Path
import re
import runpy
from tempfile import TemporaryDirectory

root = Path(__file__).resolve().parents[1]
build = runpy.run_path(str(root / "scripts/build-website.py"))["build"]
locales = re.search(r"knownRegions: \[(.*?)\]", (root / "AppleApp/project.yml").read_text())[1].split(", ")
script = (root / "website/site.js").read_text()
for locale in locales:
    if locale != "en":
        assert re.search(rf'^  "?{re.escape(locale)}"?: \[', script, re.M), locale

with TemporaryDirectory() as tmp:
    for version, number in [("1.2.2", 115), ("2.0.0", 200)]:
        name = f"BitChord-{version}-build{number}-ios-unsigned.ipa"
        manifest = dict(version=version, build=number, artifacts=[
            dict(platform="ios", name=name, minimumOS="iOS 18.0")
        ])
        out = Path(tmp) / version
        build(manifest, out)
        page = (out / "index.html").read_text()
        assert f"BitChord {version}" in page and f"</bdi> {number}" in page
        assert page.count(".ipa\"") == 1 and f"/v{version}/{name}" in page
        for feed in ("source.json", "flarestore.json"):
            assert f"/releases/latest/download/{feed}" in page
        for asset in re.findall(r'(?:src|href)="\./(.*?)"', page):
            assert (out / asset).is_file(), asset
        for anchor in re.findall(r'href="#(.*?)"', page):
            assert f'id="{anchor}"' in page, anchor
        for change in (dict(version=version + "-rc.5"), dict(build=number + 1)):
            try:
                build({**manifest, **change}, Path(tmp) / "invalid")
            except ValueError:
                continue
            raise AssertionError(change)
print(f"PASS website links, release validation, assets and {len(locales)} release label locales")
