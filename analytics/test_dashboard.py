import sqlite3
import unittest
from dashboard import render


class Dashboard(unittest.TestCase):
    def test_export(self):
        db = sqlite3.connect(":memory:")
        db.executescript("""
        CREATE TABLE totals(day,version,channel,metric,value,n);
        CREATE TABLE seen(token);
        INSERT INTO seen VALUES('private-token');
        INSERT INTO totals VALUES('2026-12-31','1.2.2','preview','active','day',42);
        """)
        page = render(db)
        self.assertIn('"active","day",42', page)
        self.assertNotIn("private-token", page)
        self.assertNotIn("@DATA@", page)
        self.assertNotIn("@LABELS@", page)
        from pathlib import Path
        import re
        base = Path(__file__).resolve().parent
        project = (base.parent / "AppleApp/project.yml").read_text()
        locales = re.search(r"knownRegions: \[(.+?)\]", project)[1].split(", ")
        self.assertEqual(set(locales), {row.split("|")[0] for row in
                         (base / "labels.txt").read_text().splitlines()})
