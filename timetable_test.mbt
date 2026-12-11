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
test "stop discovery ranks IDs and names and returns only stations and platforms" {
  let files = sample()
  files["stops.txt"] = "stop_id,stop_name,location_type,parent_station\nS,中央 Central,1,\nT,Central,0,S\n01,CENTRAL,0,S\n02,Other,0,\nCentral,Other,0,\nENT,Central,2,S"
  let board = @self.load(files)
  assert_eq(board.find_stops(" Central ").map(s => s.stop_id), [
    "Central", "01", "T", "S",
  ])
  assert_eq(board.find_stops("中央").map(s => s.stop_id), ["S"])
  assert_eq(board.resolve_stop("Central").stop_id, "Central")
  assert_eq(board.resolve_stop("中央").stop_id, "S")
  let ambiguous = try {
    ignore(board.resolve_stop("central"))
    ""
  } catch {
    Invalid(message) => message
  }
  assert_true(ambiguous.contains("\"01\" and \"T\""))
  assert_eq(board.find_stops("ENT"), board.find_stops("ent"))
  assert_true(board.find_stops("unknown").is_empty())
  let blank = try {
    ignore(board.find_stops("  "))
    false
  } catch {
    Invalid(_) => true
  }
  assert_true(blank)
}

///|
test "previous pickups include ties at the anchor and respect service-day limits" {
  let board = @self.load(sample())
  let rows = board.departures("01", "20261207", "08:00:00", previous=true)
  assert_eq(rows.map(d => d.trip_id), ["B", "A"])
  assert_true(
    board.departures("01", "20261207", "07:59:59", previous=true).is_empty(),
  )
  assert_true(
    board
    .departures("01", "20261207", "25:10:00", previous=true, limit=0)
    .is_empty(),
  )
  let night = board.departures(
    "01",
    "20261207",
    "99:59:59",
    previous=true,
    route_id="R",
    limit=1,
  )
  assert_eq(night.map(d => (d.trip_id, d.stop_sequence)), [("B", 20)])
  let holiday = board.departures("01", "20261208", "25:10:00", previous=true)
  assert_eq(holiday.map(d => d.trip_id), ["E"])
}

///|
test "validate optional route catalog without requiring it in minimal feeds" {
  let files = sample()
  files["routes.txt"] = "route_id\nQ\nR"
  ignore(@self.load(files))
  for
    (catalog, expected) in [
      ("route_id\nQ", "unknown route R"),
      ("route_id\nR\nR", "duplicate route_id R"),
    ] {
    files["routes.txt"] = catalog
    let error = try {
      ignore(@self.load(files))
      ""
    } catch {
      Invalid(msg) => msg
    }
    assert_true(error.contains(expected))
  }
}

///|
test "board labels preserve leading zeros, long names and uncatalogued IDs" {
  let files = sample()
  for
    (catalog, b, a) in [
      (
        "route_id,route_short_name,route_long_name\nR,007,Harbor Express\nQ,,\"West, via Hill\"",
        "007", "West, via Hill",
      ),
      ("route_id,route_long_name\nR,\nQ,West", "R", "West"),
    ] {
    files["routes.txt"] = catalog
    let rows = @self.load(files).departures("01", "20261207", "00:00:00")
    assert_eq(rows.map(d => (d.route_id, d.route_label)), [
      ("Q", a),
      ("R", b),
      ("R", b),
    ])
  }
  files.remove("routes.txt")
  let rows = @self.load(files).departures("01", "20261207", "00:00:00")
  assert_eq(rows.map(d => d.route_label), ["Q", "R", "R"])
}

///|
test "direction filter uses trip metadata within one route before applying limit" {
  let files = sample()
  files["trips.txt"] = "route_id,trip_id,service_id,direction_id\nR,A,WK,1\nR,B,WK,0\nR,E,EX,\nQ,X,WK,0"
  files["stop_times.txt"] = files["stop_times.txt"] + "\nX,01,1,07:00:00,0,"
  let board = @self.load(files)
  for (direction, expected) in [(0, "B"), (1, "A")] {
    let rows = board.departures(
      "01",
      "20261207",
      "00:00:00",
      route_id="R",
      direction_id=direction,
      limit=1,
    )
    assert_eq(rows.map(d => (d.trip_id, d.direction_id)), [
      (expected, Some(direction)),
    ])
  }
  assert_eq(
    board.departures("01", "20261208", "00:00:00").map(d => d.direction_id),
    [None],
  )
  assert_true(
    board
    .departures("01", "20261208", "00:00:00", route_id="R", direction_id=0)
    .is_empty(),
  )
  let bad = try {
    ignore(
      board.departures(
        "01",
        "20261207",
        "00:00:00",
        route_id="R",
        direction_id=2,
      ),
    )
    ""
  } catch {
    Invalid(msg) => msg
  }
  assert_true(bad.contains("direction_id"))
  files["trips.txt"] = "route_id,trip_id,service_id,direction_id\nR,B,WK,2"
  let error = try {
    ignore(@self.load(files))
    ""
  } catch {
    Invalid(msg) => msg
  }
  assert_true(error.contains("trips.txt:2: invalid direction_id"))
}

///|
test "station sorts across platforms before applying route and limit" {
  let files = sample()
  files["stops.txt"] = "stop_id,location_type,parent_station\n01,0,H\n02,,H\nentry,2,H\nnode,3,H\nboarding,4,01\nH,1,\nempty,1,"
  files["stop_times.txt"] = "trip_id,stop_id,stop_sequence,departure_time,pickup_type\nB,02,10,8:00:00,0\nA,01,7,8:00:00,0\nB,01,11,8:04:00,0\nB,01,12,8:05:00,1\nE,02,1,7:00:00,0"
  let board = @self.load(files)
  let top = board.departures("H", "20261207", "8:00:00", limit=2)
  assert_eq(top.map(d => (d.trip_id, d.stop_id)), [("A", "01"), ("B", "02")])
  let route = board.departures("H", "20261207", "8:00:00", route_id="R")
  assert_eq(route.map(d => d.stop_sequence), [10, 11])
  assert_eq(board.departures("H", "20261208", "0:00:00").map(d => d.trip_id), [
    "E",
  ])
  for location in ["entry", "node", "boarding", "empty"] {
    assert_true(board.departures(location, "20261207", "0:00:00").is_empty())
  }
}

///|
test "resolve passenger-facing names and platform codes from boarding IDs" {
  let files = sample()
  files["stops.txt"] = "stop_id,stop_name,platform_code,location_type,parent_station\n01,\"Pier, East\",04,0,H\n02,Terminal,,,\nH,Harbor,,1,"
  let board = @self.load(files)
  let dep = board.departures("H", "20261207", "08:00:00", limit=1)[0]
  let info = board.stop_info(dep.stop_id).unwrap()
  assert_eq(
    (info.stop_name, info.platform_code, info.parent_station),
    ("Pier, East", "04", "H"),
  )
  assert_eq(board.stop_info(info.parent_station).unwrap().stop_name, "Harbor")
  assert_eq(board.stop_info("02").unwrap().location_type, "0")
  assert_true(board.stop_info("unknown") is None)
}

///|
test "reject malformed station references and station-level stop times" {
  for
    locations in [
      "01,0,missing\n02,0,", "01,1,02\n02,1,", "01,2,\n02,0,", "01,0,02\n02,0,",
      "01,4,02\n02,1,", "01,5,\n02,0,",
    ] {
    let files = sample()
    files["stops.txt"] = "stop_id,location_type,parent_station\n" + locations
    let error = try {
      ignore(@self.load(files))
      ""
    } catch {
      Invalid(message) => message
    }
    assert_true(error.contains("stops.txt:2"))
  }
  let files = sample()
  files["stops.txt"] = "stop_id,location_type\n01,1\n02,0"
  let error = try {
    ignore(@self.load(files))
    ""
  } catch {
    Invalid(message) => message
  }
  assert_true(error.contains("stop_times.txt:2"))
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
test "regular boarding excludes phone and driver arrangements before counting results" {
  let board = @self.load(sample())
  let first = board.departures(
    "01",
    "20261207",
    "00:00:00",
    regular_pickup_only=true,
    limit=1,
  )
  assert_eq(first.map(d => (d.trip_id, d.stop_sequence)), [("B", 10)])
  assert_true(
    board
    .departures("01", "20261207", "25:00:00", regular_pickup_only=true)
    .is_empty(),
  )
  assert_eq(
    board
    .departures("01", "20261208", "00:00:00", regular_pickup_only=true)
    .map(d => d.trip_id),
    ["E"],
  )
}

///|
test "preserve estimated, exact and unspecified times on the station board" {
  let files = sample()
  let header = "trip_id,stop_id,stop_sequence,arrival_time,departure_time,timepoint\n"
  files["stops.txt"] = "stop_id,location_type,parent_station\nH,1,\n01,0,H\n02,0,H"
  files["stop_times.txt"] = header +
    "B,01,1,8:00:00,8:00:00,0\nB,02,2,8:01:00,8:01:00,1\nB,01,3,,8:02:00,"
  let rows = @self.load(files).departures("H", "20261207", "08:00:00")
  assert_eq(rows.map(d => d.timepoint), [Some(0), Some(1), None])
  for invalid in ["B,01,1,8:00:00,,1", "B,01,1,,8:00:00,1", "B,01,1,,,9"] {
    files["stop_times.txt"] = header + invalid
    let message = try {
      ignore(@self.load(files))
      ""
    } catch {
      Invalid(msg) => msg
    }
    assert_true(
      message.contains("stop_times.txt:2:") && message.contains("timepoint"),
    )
  }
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
test "compare arrivals and departures numerically across midnight at one stop" {
  let files = sample()
  let header = "trip_id,stop_id,stop_sequence,arrival_time,departure_time\n"
  files["stop_times.txt"] = header +
    "B,01,1,23:59:00,24:01:00\nA,01,2,8:00:00,08:00:00"
  let trips = @self.load(files).departures("01", "20261207", "00:00:00")
  assert_eq(trips.map(d => d.trip_id), ["A", "B"])
  files["stop_times.txt"] = header + "B,01,1,24:01:00,00:02:00"
  let message = try {
    ignore(@self.load(files))
    ""
  } catch {
    Invalid(msg) => msg
  }
  assert_true(
    message.contains("stop_times.txt:2: departure_time precedes arrival_time"),
  )
}

///|
test "trip chronology follows numeric sequence including untimed and arrival-only stops" {
  let files = sample()
  let header = "trip_id,stop_id,stop_sequence,arrival_time,departure_time,pickup_type\n"
  let first = "B,01,2,,23:59:00,0\nB,02,9,,,0"
  files["stop_times.txt"] = header +
    "B,01,33,24:01:00,24:01:00,0\nB,02,10,23:59:00,,1\n" +
    first
  let rows = @self.load(files).departures("01", "20261207", "23:00:00")
  assert_eq(rows.map(d => d.stop_sequence), [2, 33])
  for
    (last, detail) in [
      ("B,02,10,00:01:00,,1", "goes backwards"),
      ("B,02,10,,00:01:00,1", "goes backwards"),
      ("B,02,10,99:99:99,,1", "arrival_time"),
      ("B,02,9,,,1", "duplicate"),
    ] {
    files["stop_times.txt"] = header + first + "\n" + last
    let message = try {
      ignore(@self.load(files))
      ""
    } catch {
      Invalid(msg) => msg
    }
    assert_true(message.contains(detail))
  }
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
test "mixed boards check each service for the requested operating date" {
  let files = sample()
  files["stop_times.txt"] = "trip_id,stop_id,stop_sequence,departure_time\nE,01,1,08:00:00\nE,01,2,08:01:00\nA,01,1,08:02:00\nB,01,1,08:03:00\nE,01,3,08:04:00"
  let board = @self.load(files)
  for
    (date, expected) in [
      ("20261208", ["E", "E", "E"]),
      ("20261207", ["A", "B"]),
      ("20261208", ["E", "E", "E"]),
    ] {
    assert_eq(
      board.departures("01", date, "08:00:00").map(d => d.trip_id),
      expected,
    )
  }
  assert_eq(
    board
    .departures("01", "20261207", "08:00:00", route_id="R", limit=1)
    .map(d => d.trip_id),
    ["B"],
  )
}

///|
test "single-calendar station respects exceptions and still validates inactive queries" {
  let files = sample()
  files["stops.txt"] = "stop_id,location_type,parent_station\n01,0,H\n02,0,H\nH,1,"
  files["stop_times.txt"] = "trip_id,stop_id,stop_sequence,departure_time\nA,01,1,08:00:00\nB,02,1,09:00:00"
  let board = @self.load(files)
  for
    (date, expected) in [
      ("20261207", ["A", "B"]),
      ("20261208", []),
      ("20261209", ["A", "B"]),
    ] {
    assert_eq(
      board.departures("H", date, "08:00:00").map(d => d.trip_id),
      expected,
    )
  }
  let error = try {
    ignore(board.departures("H", "20261208", "08:00:00", until_time="07:00:00"))
    ""
  } catch {
    Invalid(msg) => msg
  }
  assert_true(error.contains("until_time"))
}

///|
test "reject zone and group boarding locations instead of indexing a conflicting stop" {
  let files = sample()
  for field in ["location_group_id", "location_id"] {
    let header = "trip_id,stop_id,stop_sequence,departure_time," + field + "\n"
    files["stop_times.txt"] = header + "B,01,1,08:00:00,"
    assert_eq(
      @self.load(files).departures("01", "20261207", "00:00:00").length(),
      1,
    )
    for stop in ["01", ""] {
      files["stop_times.txt"] = header + "B," + stop + ",1,08:00:00,z"
      let message = try {
        ignore(@self.load(files))
        ""
      } catch {
        Invalid(msg) => msg
      }
      assert_true(
        message.contains("stop_times.txt:2:") && message.contains(field),
      )
    }
  }
}

///|
test "inspect active calendar services independently of trips and stop times" {
  let files = sample()
  files["calendar_dates.txt"] = files["calendar_dates.txt"] + "\nAUX,20261208,1"
  let board = @self.load(files)
  assert_eq(board.active_service_ids("20261207"), ["WK"])
  assert_eq(board.active_service_ids("20261208"), ["AUX", "EX"])
  assert_eq(board.active_service_ids("20261206"), [])
  let error = try {
    ignore(board.active_service_ids("20260230"))
    ""
  } catch {
    Invalid(msg) => msg
  }
  assert_true(error.contains("service_date"))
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
test "adjacent departure windows have no gaps or duplicate boundary trips" {
  let board = @self.load(sample())
  let early = board.departures(
    "01",
    "20261207",
    "08:00:00",
    until_time="25:10:00",
  )
  let late = board.departures(
    "01",
    "20261207",
    "25:10:00",
    until_time="25:10:01",
  )
  assert_eq(early.map(d => d.stop_sequence), [7, 10])
  assert_eq(late.map(d => d.stop_sequence), [20])
  assert_true(
    board
    .departures("01", "20261207", "08:00:00", until_time="08:00:00")
    .is_empty(),
  )
  for end in ["7:59:59", "x"] {
    let message = try {
      ignore(board.departures("01", "20261207", "08:00:00", until_time=end))
      ""
    } catch {
      Invalid(msg) => msg
    }
    assert_true(message.contains("until_time"))
  }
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

///|
test "CSV diagnostics distinguish field counts, header fields and text positions" {
  let files = sample()
  for
    (source, detail) in [
      ("", "empty CSV"),
      ("stop_id,,name", "empty header at line 1, field 2"),
      ("stop_id,\"x\ny\",\"x\ny\"", "duplicate header \"x\\ny\" at field 3"),
      ("stop_id,stop_name\nB\"bad,C", "unexpected quote at line 2, column 2"),
      (
        "stop_id,stop_name\nA,\"east\"z", "unexpected character after closing quote at line 2, column 9",
      ),
      (
        "stop_id,stop_name\nA,\"east\nside", "unclosed quote starting at line 2, column 3",
      ),
      (
        "stop_id,stop_name\nA,\"East\nGate\"\nB,West,extra", "record starting at line 4 has 3 fields, expected 2",
      ),
      ("stop_id,stop_name\nA,B\rX", "expected LF after CR at line 2, column 4"),
    ] {
    files["stops.txt"] = source
    let message = try {
      ignore(@self.load(files))
      ""
    } catch {
      Invalid(msg) => msg
    }
    assert_eq(message, "stops.txt: " + detail)
  }
}
