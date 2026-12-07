"""Compare the packaged demo schedule with Python's independent weekday calculation."""

import datetime as dt
import json
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
CLI = ROOT / "_build/js/release/build/cmd/main/main.js"


def run(stop, date, start, status=0):
    result = subprocess.run(
        ["node", str(CLI), str(ROOT / "examples/demo"), stop, date, start],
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
assert "Unknown stop_id" in run("missing", "20261207", "0:00:00", 2)
print("Verified 31 service days, overnight pickup, terminal and unknown stop.")
