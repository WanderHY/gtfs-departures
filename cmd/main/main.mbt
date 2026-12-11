///|
extern "js" fn fail(message : String) -> Unit =
  #| msg => { console.error(msg); process.exitCode = 2 }

///|
fn run(
  dir : String,
  stop : String,
  date : String,
  time : String,
  options : ArrayView[String],
) -> Unit raise @gtfs.FeedError {
  let mut limit = 10
  let mut route = None
  let mut direction = None
  let mut until = None
  let mut regular = false
  let mut previous = false
  let mut by_name = false
  let seen = Set([])
  let mut rest = options
  while !rest.is_empty() {
    let token = rest[0]
    let inline_route = token.has_prefix("--route=")
    let flag = if inline_route { "--route" } else { token }
    if seen.contains(flag) {
      raise @gtfs.Invalid("Repeated option: " + flag)
    }
    seen.insert(flag)
    if inline_route {
      let value = token[8:]
      if value.trim().is_empty() {
        raise @gtfs.Invalid("Missing value for --route")
      }
      route = Some(value.to_owned())
      rest = rest[1:]
      continue
    }
    match rest {
      ["--by-name", .. tail] => {
        by_name = true
        rest = tail
      }
      ["--previous", .. tail] => {
        previous = true
        rest = tail
      }
      ["--regular-only", .. tail] => {
        regular = true
        rest = tail
      }
      ["--route", value, .. tail] => {
        if value.trim().is_empty() || value.has_prefix("--") {
          raise @gtfs.Invalid(
            "Missing value for --route (use --route=ID for IDs beginning with --)",
          )
        }
        route = Some(value)
        rest = tail
      }
      ["--direction", value, .. tail] => {
        direction = match value {
          "0" => Some(0)
          "1" => Some(1)
          _ => raise @gtfs.Invalid("--direction expects 0 or 1")
        }
        rest = tail
      }
      ["--until", value, .. tail] => {
        until = Some(value)
        rest = tail
      }
      ["--limit", value, .. tail] => {
        if value.is_empty() || value.iter().any(c => c < '0' || c > '9') {
          raise @gtfs.Invalid("--limit expects a nonnegative integer")
        }
        limit = @string.parse_int(value[:], radix=10) catch {
          _ => raise @gtfs.Invalid("--limit out of range")
        }
        rest = tail
      }
      ["--route"] | ["--direction"] | ["--until"] | ["--limit"] =>
        raise @gtfs.Invalid("Missing value for " + flag)
      _ => raise @gtfs.Invalid("Unknown option: " + flag)
    }
  }
  let board = load_directory(dir)
  let stop_id = if by_name { board.resolve_stop(stop).stop_id } else { stop }
  let rows = board.departures(
    stop_id,
    date,
    time,
    limit~,
    route_id?=route,
    direction_id?=direction,
    until_time?=until,
    regular_pickup_only=regular,
    previous~,
  )
  println(@json.to_json(rows).stringify(indent=2))
}

///|
fn load_directory(dir : String) -> @gtfs.Timetable raise @gtfs.FeedError {
  let is_directory = @fs.is_dir(dir) catch {
    _ => raise @gtfs.Invalid("Cannot open GTFS directory: " + dir)
  }
  if !is_directory {
    raise @gtfs.Invalid("Expected a GTFS directory: " + dir)
  }
  let files : Map[String, String] = Map([])
  for
    name in [
      "stops.txt", "trips.txt", "stop_times.txt", "calendar.txt", "calendar_dates.txt",
      "frequencies.txt", "routes.txt",
    ] {
    let path = dir + "/" + name
    if !@fs.path_exists(path) {
      continue
    }
    let bytes = @fs.read_file_to_bytes(path) catch {
      _ => raise @gtfs.Invalid("Cannot read " + path)
    }
    files[name] = @utf8.decode(bytes[:]) catch {
      _ => raise @gtfs.Invalid("Invalid UTF-8: " + path)
    }
  }
  @gtfs.load(files)
}

///|
fn main {
  let args = @env.args()
  let usage =
    #|Usage: moon run cmd/main -- FEED_DIRECTORY STOP SERVICE_DATE REFERENCE_TIME [--by-name] [--route ID [--direction 0|1]] [--until TIME | --previous] [--limit N] [--regular-only]
    #|       moon run cmd/main -- FEED_DIRECTORY --find-stop NAME_OR_ID
  match args[2:] {
    ["--help"] | ["-h"] => println(usage)
    [dir, "--find-stop", query] =>
      try {
        let matches = load_directory(dir).find_stops(query)
        println(@json.to_json(matches).stringify(indent=2))
      } catch {
        Invalid(message) => fail(message)
      }
    [dir, stop, date, time, .. options] =>
      run(dir, stop, date, time, options) catch {
        Invalid(message) => fail(message)
      }
    _ => fail(usage)
  }
}
