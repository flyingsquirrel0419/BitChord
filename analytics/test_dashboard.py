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
