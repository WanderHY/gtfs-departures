///|
fn sample() -> Map[String, String] {
  {
    "stops.txt": "\u{feff}stop_name,stop_id\r\n\"Harbor, East\",01\r\nTerminal,02",
    "trips.txt": "route_id,trip_id,service_id,trip_headsign\nR,B,WK,East\nQ,A,WK,West\nQ,E,EX,Extra",
    "stop_times.txt": (
      #|trip_id,stop_id,stop_sequence,departure_time,pickup_type,stop_headsign
      #|B,01,20,25:10:00,2,Night
      #|B,01,10,8:00:00,0,
      #|B,02,30,25:20:00,1,
      #|A,01,7,08:00:00,3,
      #|A,02,8,,,
      #|E,01,1,09:30:00,,
    ),
    "calendar.txt": "service_id,monday,tuesday,wednesday,thursday,friday,saturday,sunday,start_date,end_date\nWK,1,1,1,1,1,0,0,20261130,20261231",
    "calendar_dates.txt": "service_id,date,exception_type\nWK,20261208,2\nEX,20261208,1",
  }
}

///|
test "time ordering, repeated stop visits and headsigns" {
  let board = @self.load(sample())
  let rows = board.departures("01", "20261207", "8:00:00")
  assert_eq(rows.map(d => d.trip_id), ["A", "B", "B"])
  assert_eq(rows.map(d => d.stop_sequence), [7, 10, 20])
  assert_eq(rows.map(d => d.pickup_type), [3, 0, 2])
  assert_eq(rows.map(d => d.headsign), ["West", "East", "Night"])
}

///|
test "inclusive boundary past midnight and no pickup at terminal" {
  let board = @self.load(sample())
  let late = board.departures("01", "20261207", "25:10:00")
  assert_eq(late.length(), 1)
  assert_eq(late[0].seconds_since_start, 90600)
  assert_true(board.departures("01", "20261207", "25:10:01").is_empty())
  assert_true(board.departures("02", "20261207", "0:00:00").is_empty())
}

///|
test "holiday exceptions, weekday and inclusive date boundaries" {
  let board = @self.load(sample())
  assert_eq(board.departures("01", "20261208", "0:00:00").map(d => d.trip_id), [
    "E",
  ])
  for d in ["20261130", "20261231"] {
    assert_eq(board.departures("01", d, "0:00:00").length(), 3)
  }
  for d in ["20261129", "20261205", "20261206", "20270101"] {
    assert_true(board.departures("01", d, "0:00:00").is_empty())
  }
}

///|
test "calendar dates alone and leap day validation" {
  let files = sample()
  files.remove("calendar.txt")
  files["calendar_dates.txt"] = "service_id,date,exception_type\nWK,20240229,1\nEX,20241202,1"
  let board = @self.load(files)
  assert_eq(board.departures("01", "20240229", "0:00:00").length(), 3)
  assert_true(board.departures("01", "20240301", "0:00:00").is_empty())
}

///|
test "route filter and limit apply after service filtering" {
  let board = @self.load(sample())
  let rows = board.departures(
    "01",
    "20261207",
    "00:00:00",
    route_id="R",
    limit=1,
  )
  assert_eq(rows.map(d => d.trip_id), ["B"])
  assert_true(board.departures("01", "20261207", "0:00:00", limit=0).is_empty())
}

///|
test "bad query arguments return a public error" {
  let board = @self.load(sample())
  for
    (stop, date, at, limit) in [
      ("1", "20261207", "0:00:00", 1),
      ("01", "20250229", "0:00:00", 1),
      ("01", "20261207", "24:60:00", 1),
      ("01", "20261207", "8:0:00", 1),
      ("01", "20261207", "8:00:00", -1),
    ] {
    let rejected = try {
      ignore(board.departures(stop, date, at, limit~))
      false
    } catch {
      Invalid(_) => true
    }
    assert_true(rejected)
  }
}

///|
test "bad source rows are rejected with their source name" {
  for
    (name, content) in [
      ("stops.txt", "stop_id\n01\n01"),
      ("stops.txt", "stop_name\nA"),
      ("stops.txt", "stop_id\n\"unfinished"),
      ("trips.txt", "trip_id,route_id,service_id\nB,R,unknown"),
      (
        "stop_times.txt", "trip_id,stop_id,stop_sequence,departure_time\nB,missing,1,0:00:00",
      ),
      (
        "stop_times.txt", "trip_id,stop_id,stop_sequence,departure_time\nmissing,01,1,0:00:00",
      ),
      (
        "stop_times.txt", "trip_id,stop_id,stop_sequence,departure_time\nB,01,1,0:00:00\nB,02,01,1:00:00",
      ),
      (
        "calendar_dates.txt", "service_id,date,exception_type\nWK,20261208,1\nWK,20261208,2",
      ),
      (
        "frequencies.txt", "trip_id,start_time,end_time,headway_secs\nB,8:00:00,9:00:00,600",
      ),
    ] {
    let files = sample()
    files[name] = content
    let error = try {
      ignore(@self.load(files))
      ""
    } catch {
      Invalid(message) => message
    }
    assert_true(error.contains(name))
  }
}
