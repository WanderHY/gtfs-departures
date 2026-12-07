"""Verify the public library and station CLI using the actual release archive."""

import argparse
import json
import subprocess
import tempfile
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
MODULE = "WanderHY/gtfs-departures"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--registry", action="store_true", help="install the public version in a separate project")
    args = parser.parse_args()
    if not args.registry:
        subprocess.run(["moon", "package"], cwd=ROOT, check=True)
    version_line = next(line for line in (ROOT / "moon.mod").read_text(encoding="utf-8").splitlines()
                        if line.startswith("version = "))
    version = json.loads(version_line.split("=", 1)[1])
    archive = ROOT / "_build/publish" / f"{MODULE.replace('/', '-')}-{version}.zip"
    with tempfile.TemporaryDirectory(prefix="gtfs-package-") as temp:
        workspace = Path(temp)
        consumer = workspace / "consumer"
        consumer.mkdir()
        manifest = 'name = "demo/consumer"\nversion = "0.0.1"\npreferred_target = "js"\n'
        if args.registry:
            (consumer / "moon.mod").write_text(manifest, encoding="utf-8")
            subprocess.run(["moon", "add", f"{MODULE}@{version}"], cwd=consumer, check=True)
            package = consumer / ".mooncakes" / MODULE
        else:
            package = workspace / "package"
            with zipfile.ZipFile(archive) as bundle:
                bundle.extractall(package)
            (workspace / "moon.work").write_text('members = ["package","consumer"]\n', encoding="utf-8")
            (consumer / "moon.mod").write_text(manifest + f'import {{ "{MODULE}@{version}" }}\n', encoding="utf-8")
        assert (package / "LICENSE").is_file()
        demo = package / "examples/demo"
        command = ["moon", "run", "cmd/main", "--", str(demo), "CENTRAL", "20261207", "08:00:00"]
        output = subprocess.run(command, cwd=package, check=True, capture_output=True,
                                encoding="utf-8", timeout=90)
        rows = json.loads(output.stdout)
        assert [(row["trip_id"], row["stop_id"]) for row in rows] == [
            ("day", "A"), ("shuttle", "A2"), ("night", "A")
        ]

        event = subprocess.run(
            ["moon", "run", "cmd/main", "--", "examples/festival", "H", "20261212", "23:45:00",
             "--route", "F", "--direction", "0", "--regular-only"], cwd=package, check=True,
            capture_output=True, encoding="utf-8", timeout=90)
        assert [(r["trip_id"], r["route_label"], r["departure_time"]) for r in json.loads(event.stdout)] == [
            ("night", "007", "24:05:00")]
        (consumer / "moon.pkg").write_text(f'import {{ "{MODULE}" @gtfs }} for "test"\n', encoding="utf-8")
        fields = ",\n".join(json.dumps(p.name) + ": " + json.dumps(p.read_text(encoding="utf-8"))
                            for p in sorted(demo.glob("*.txt")))
        (consumer / "consumer_test.mbt").write_text(
            'test "station holiday service" {\nlet files : Map[String,String] = {\n' + fields +
            '\n}\nlet board = @gtfs.load(files)\n'
            'let rows = board.departures("CENTRAL","20261208","00:00:00",route_id="R1",direction_id=0,limit=1)\n'
            'assert_eq(rows.map(d => (d.route_label,d.direction_id)), [("1",Some(0))])\n'
            'assert_eq(rows.map(d => (d.trip_id, d.stop_id)), [("special","A")])\n'
            'assert_eq(board.active_service_ids("20261208"), ["EX"])\n'
            'let morning = board.departures("CENTRAL","20261207","08:00:00",'
            'until_time="08:05:00",regular_pickup_only=true)\n'
            'assert_eq(morning.map(d => d.trip_id), ["day"])\n'
            'let platform = board.stop_info(morning[0].stop_id).unwrap()\n'
            'assert_eq((platform.stop_name,platform.parent_station),("Central Platform A","CENTRAL"))\n}\n',
            encoding="utf-8",
        )
        subprocess.run(["moon", "test", "--deny-warn", "-p", "demo/consumer"], cwd=consumer, check=True)
    print("Verified license, samples, CLI and external consumer using " +
          ("the public Mooncakes package." if args.registry else "the local archive."))


if __name__ == "__main__":
    main()
