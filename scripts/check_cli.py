"""Compare the packaged demo schedule with Python's independent weekday calculation."""

import datetime as dt
import json
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
CLI = ROOT / "_build/js/release/build/cmd/main/main.js"


def run(stop, date, start, *options, status=0):
    result = subprocess.run(
        ["node", str(CLI), str(ROOT / "examples/demo"), stop, date, start, *options],
        capture_output=True, encoding="utf-8", timeout=15,
    )
    assert result.returncode == status, (date, result.stdout, result.stderr)
    if status:
        assert not result.stdout and result.stderr
        return result.stderr
    assert not result.stderr
    return json.loads(result.stdout)


for number in range(1, 32):
    day = dt.date(2026, 12, number)
    expected = ["day", "night"] if day.weekday() < 5 else []
    if number == 8:
        expected = ["special"]
    assert [row["trip_id"] for row in run("A", day.strftime("%Y%m%d"), "0:00:00")] == expected

night, = run("A", "20261207", "23:00:00")
assert night["departure_time"] == "24:15:00" and night["route_id"] == "R1"
assert run("B", "20261207", "0:00:00") == []
assert "Unknown stop_id" in run("missing", "20261207", "0:00:00", status=2)
station = ("CENTRAL", "20261207", "08:00:00")
assert [d["trip_id"] for d in run(*station, "--route", "R1", "--regular-only", "--until", "08:05:00")] == ["day"]
assert len(run(*station, "--limit", "1")) == 1
assert run(*station, "--limit", "0") == run(*station, "--route", "missing") == []
for args in [("--until",), ("--until", "7:59:59"), ("--limit", "-1"), ("--limit", "2147483648"),
             ("--Regular",), ("--route",), ("--regular-only", "--regular-only")]:
    assert run(*station, *args, status=2)
for date, start in [("20261207", "08:00:00"), ("20261207", "08:00:01"),
                    ("20261207", "23:00:00"), ("20261208", "0:00:00"), ("20261206", "0:00:00")]:
    platforms = run("A", date, start) + run("A2", date, start)
    expected = sorted(platforms, key=lambda d: (d["seconds_since_start"], d["trip_id"], d["stop_sequence"]))
    assert run("CENTRAL", date, start) == expected, (date, start)
assert [d["stop_id"] for d in run("CENTRAL", "20261207", "08:00:00")] == ["A", "A2", "A"]
print("Verified 31 service days, overnight pickup, stop errors and five station/platform comparisons.")
