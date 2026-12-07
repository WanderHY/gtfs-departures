///|
extern "js" fn fail(message : String) -> Unit =
  #| msg => { console.error(msg); process.exitCode = 2 }

///|
fn run(
  dir : String,
  stop : String,
  date : String,
  time : String,
) -> Unit raise @gtfs.FeedError {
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
  let board = @gtfs.load(files)
  println(@json.to_json(board.departures(stop, date, time)).stringify(indent=2))
}

///|
fn main {
  let args = @env.args()
  let usage = "Usage: moon run cmd/main -- FEED_DIRECTORY STOP_ID SERVICE_DATE FROM_TIME"
  match args[2:] {
    ["--help"] | ["-h"] => println(usage)
    [dir, stop, date, time] =>
      run(dir, stop, date, time) catch {
        Invalid(message) => fail(message)
      }
    _ => fail(usage)
  }
}
