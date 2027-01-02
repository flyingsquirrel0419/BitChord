"""Generate a private, self-contained dashboard. Never export the seen table."""
import datetime
import json
from pathlib import Path
import sqlite3
import sys


def render(db):
    rows = db.execute("SELECT day,version,channel,metric,value,n FROM totals ORDER BY day").fetchall()
    # Reports stored before build reporting began are still part of the denominator.
    reported = {}
    for d, v, c, metric, _, n in rows:
        if metric == "build":
            key = (d, v, c)
            reported[key] = reported.get(key, 0) + n
    for d, v, c, metric, value, n in rows.copy():
        if metric == "active" and value == "day":
            missing = n - reported.get((d, v, c), 0)
            if missing > 0:
                rows.append((d, v, c, "build", "unknown", missing))
    rows.sort(key=lambda row: row[0])
    payload = json.dumps(rows, separators=(",", ":")).replace("<", r"\u003c")
    now = datetime.datetime.now(datetime.timezone.utc).isoformat(timespec="seconds")
    labels = {}
    for line in Path(__file__).with_name("labels.txt").read_text().splitlines():
        language, *strings = line.split("|")
        if len(strings) != 24 or not all(strings):
            raise ValueError(language)
        labels[language] = strings
    return Path(__file__).with_name("dashboard.html").read_text().replace("@LABELS@", json.dumps(labels)).replace("@TIME@", now).replace("@DATA@", payload)


if __name__ == "__main__":
    with sqlite3.connect(Path(sys.argv[1]).resolve().as_uri() + "?mode=ro", uri=True) as connection:
        print(render(connection))
