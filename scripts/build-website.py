"""Render the product site from a verified stable iOS release manifest."""
import argparse
import json
from pathlib import Path
import re
import shutil

source = Path(__file__).resolve().parents[1] / "website"


def build(manifest, destination):
    version = manifest["version"]
    number = manifest["build"]
    if not re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", version) or type(number) is not int or number <= 0:
        raise ValueError("Expected a stable version and positive build number")
    expected = f"BitChord-{version}-build{number}-ios-unsigned.ipa"
    ios = [a for a in manifest["artifacts"] if a["platform"] == "ios"]
    if len(ios) != 1 or ios[0]["name"] != expected or ios[0]["minimumOS"] != "iOS 18.0":
        raise ValueError("Check the iOS filename and supported OS before publishing")
    template = (source / "index.html").read_text(encoding="utf-8")
    page = template.replace("{{VERSION}}", version).replace("{{BUILD}}", str(number))
    if f"/releases/download/v{version}/{expected}" not in page or "{{" in page:
        raise ValueError("Invalid release link or unexpanded template variable")
    shutil.copytree(source, destination)
    (destination / "index.html").write_text(page, encoding="utf-8")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("manifest", type=Path)
    parser.add_argument("destination", type=Path, help="A new directory")
    args = parser.parse_args()
    build(json.loads(args.manifest.read_text()), args.destination)
