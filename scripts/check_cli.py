"""Compare the packaged demo schedule with Python's independent weekday calculation."""

import datetime as dt
import json
import shutil
import subprocess
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
CLI = ROOT / "_build/js/release/build/cmd/main/main.js"


def run(*args, status=0, feed=ROOT / "examples/demo"):
    result = subprocess.run(
        ["node", str(CLI), str(feed), *args],
        capture_output=True, encoding="utf-8", timeout=15,
    )
    assert result.returncode == status, (args, result.stdout, result.stderr)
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

festival = ROOT / "examples/festival"
station_match, = run("--find-stop", "festival hall", feed=festival)
assert (station_match["stop_id"], station_match["location_type"]) == ("H", "1")
assert [s["stop_id"] for s in run("--find-stop", "PLATFORM", feed=festival)] == ["F1", "F2"]
assert run("--find-stop", "absent", feed=festival) == []
assert "name or ID" in run("--find-stop", " ", feed=festival, status=2)
assert run(station_match["stop_id"], "20261212", "24:00:00", feed=festival)[0]["trip_id"] == "night"
reverse = ("20261212", "24:10:00", "--previous", "--route", "F", "--direction", "0", "--limit", "1")
assert run("festival hall", *reverse, "--by-name", feed=festival) == run("H", *reverse, feed=festival)
assert run("eastbound", *reverse, "--by-name", feed=festival) == run("F1", *reverse, feed=festival)
assert "Unknown stop_id" in run("festival hall", *reverse, feed=festival, status=2)
assert "No station or platform" in run("missing", *reverse, "--by-name", feed=festival, status=2)
ambiguous = run("platform", *reverse, "--by-name", feed=festival, status=2)
assert "Ambiguous" in ambiguous and '"F1" and "F2"' in ambiguous
evening = ("H", "20261212", "23:45:00", "--route", "F")
west, = run(*evening, "--direction", "1", "--limit", "1", feed=festival)
assert (west["trip_id"], west["route_label"], west["stop_id"], west["departure_time"]) == ("west", "007", "F2", "23:55:00")
east = run(*evening, "--direction", "0", feed=festival)
assert [(r["trip_id"], r["pickup_type"]) for r in east] == [("early", 2), ("night", 0)]
night, = run(*evening, "--direction", "0", "--regular-only", feed=festival)
assert (night["trip_id"], night["stop_id"], night["departure_time"]) == ("night", "F1", "24:05:00")
assert run("H", "20261213", "00:00:00", feed=festival) == []
for anchor, expected in [("23:49:59", []), ("23:50:00", ["early"]),
                         ("24:04:59", ["west", "early"]), ("24:05:00", ["night", "west", "early"])]:
    previous = run("H", "20261212", anchor, "--previous", feed=festival)
    assert [r["trip_id"] for r in previous] == expected
last, = run("H", "20261212", "24:10:00", "--previous", "--route", "F", "--direction", "0",
            "--regular-only", "--limit", "1", feed=festival)
assert (last["trip_id"], last["stop_id"], last["departure_time"]) == ("night", "F1", "24:05:00")
assert run("F1", "20261212", "24:04:59", "--previous", "--regular-only", feed=festival) == []
assert run("H", "20261213", "00:10:00", "--previous", feed=festival) == []
assert "until_time" in run(*evening, "--previous", "--until", "24:05:00", feed=festival, status=2)
assert "Repeated option" in run(*evening, "--previous", "--previous", feed=festival, status=2)
for invalid_path in [festival / "absent", festival / "trips.txt"]:
    assert str(invalid_path) in run("H", "20261212", "00:00:00", feed=invalid_path, status=2)

night, = run("A", "20261207", "23:00:00")
assert night["departure_time"] == "24:15:00" and night["route_id"] == "R1"
assert run("B", "20261207", "0:00:00") == []
assert "Unknown stop_id" in run("missing", "20261207", "0:00:00", status=2)
station = ("CENTRAL", "20261207", "08:00:00")
assert [d["trip_id"] for d in run(*station, "--route", "R1", "--regular-only", "--until", "08:05:00")] == ["day"]
assert len(run(*station, "--limit", "1")) == 1
assert [(r["trip_id"], r["route_label"], r["direction_id"])
        for r in run(*station, "--direction", "0", "--route", "R1")] == [("day", "1", 0), ("night", "1", 0)]
assert run(*station, "--route", "R1", "--direction", "1") == []
assert "requires route_id" in run(*station, "--direction", "1", status=2)
assert "expects 0 or 1" in run(*station, "--direction", "2", status=2)
assert run(*station, "--route=R1") == run(*station, "--route", "R1")
assert "Missing value for --route" in run(*station, "--route", "--regular-only", status=2)
assert "Missing value for --route" in run(*station, "--route=", status=2)
assert "Repeated option" in run(*station, "--route=R1", "--route", "R1", status=2)
with tempfile.TemporaryDirectory() as directory:
    feed = Path(directory) / "feed"
    shutil.copytree(ROOT / "examples/demo", feed)
    for name in ["routes.txt", "trips.txt"]:
        path = feed / name
        path.write_text(path.read_text(encoding="utf-8").replace("R1", "--regular-only"), encoding="utf-8")
    times = feed / "stop_times.txt"
    times.write_text("trip_id,stop_id,stop_sequence,arrival_time,departure_time,timepoint\n"
                     "day,A,2,08:02:00,08:02:00,1\nday,A2,1,08:01:00,08:01:00,0\n", encoding="utf-8")
    filtered = run(*station, "--route=--regular-only", feed=feed)
    assert [(d["stop_id"], d["timepoint"]) for d in filtered] == [("A2", 0), ("A", 1)]
    with times.open("a", encoding="utf-8") as stream:
        stream.write("day,B,3,08:00:00,,0\n")
    error = run(*station, feed=feed, status=2)
    assert "stop_times.txt:4" in error and "day" in error and "stop_sequence 3" in error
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
