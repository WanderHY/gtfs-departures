"""Verify the public library and station CLI using the actual release archive."""

import json
import subprocess
import tempfile
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
MODULE = "WanderHY/gtfs-departures"


def main():
    subprocess.run(["moon", "package"], cwd=ROOT, check=True)
    version_line = next(line for line in (ROOT / "moon.mod").read_text(encoding="utf-8").splitlines()
                        if line.startswith("version = "))
    version = json.loads(version_line.split("=", 1)[1])
    archive = ROOT / "_build/publish" / f"{MODULE.replace('/', '-')}-{version}.zip"
    with tempfile.TemporaryDirectory(prefix="gtfs-package-") as temp:
        workspace = Path(temp)
        package = workspace / "package"
        with zipfile.ZipFile(archive) as bundle:
            bundle.extractall(package)
        assert (package / "LICENSE").is_file()
        demo = package / "examples/demo"
        command = ["moon", "run", "cmd/main", "--", str(demo), "CENTRAL", "20261207", "08:00:00"]
        output = subprocess.run(command, cwd=package, check=True, capture_output=True,
                                encoding="utf-8", timeout=90)
        rows = json.loads(output.stdout)
        assert [(row["trip_id"], row["stop_id"]) for row in rows] == [
            ("day", "A"), ("shuttle", "A2"), ("night", "A")
        ]

        consumer = workspace / "consumer"
        consumer.mkdir()
        (workspace / "moon.work").write_text('members = ["package","consumer"]\n', encoding="utf-8")
        (consumer / "moon.mod").write_text(
            f'name = "demo/consumer"\nversion = "0.0.1"\npreferred_target = "js"\nimport {{ "{MODULE}@{version}" }}\n',
            encoding="utf-8",
        )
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
    print("Verified package license, CLI demo and external MoonBit consumer.")


if __name__ == "__main__":
    main()
