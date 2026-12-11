///|
/// A scheduled pickup. Times are relative to the caller's service date.
#derive(Eq, Debug, ToJson)
pub struct Departure {
  stop_id : String
  route_id : String
  /// Passenger label: short name, long name, or the original route ID.
  route_label : String
  /// Feed-defined route direction; absent when the trip does not specify it.
  direction_id : Int32?
  trip_id : String
  service_id : String
  headsign : String
  stop_sequence : Int32
  departure_time : String
  seconds_since_start : Int32
  pickup_type : Int32
  /// Raw GTFS timepoint: 0 approximate, 1 exact, None unspecified.
  timepoint : Int32?
}

///|
pub struct Timetable {
  priv stops : Map[String, StopBoard]
  priv locations : Map[String, StopInfo]
  priv services : Map[String, Service]
}

///|
priv struct StopBoard {
  departures : Array[Departure]
  shared_calendar : Service?
}

///|
/// Rider-facing labels from stops.txt. Optional text fields default to "".
#derive(Eq, Debug, ToJson)
pub struct StopInfo {
  stop_id : String
  stop_name : String
  platform_code : String
  parent_station : String
  location_type : String
}

///|
/// Look up boarding details, including for known stops with no departures.
pub fn Timetable::stop_info(self : Timetable, stop_id : String) -> StopInfo? {
  self.locations.get(stop_id)
}

///|
/// Find stations and platforms by exact ID or a substring of the stop name.
/// Exact IDs precede exact names, then other matches. Ties use stop_id.
pub fn Timetable::find_stops(
  self : Timetable,
  query : String,
) -> Array[StopInfo] raise FeedError {
  self.ranked_stops(query).map(entry => entry.1)
}

///|
/// Select the unique best match using the same ranks as find_stops.
pub fn Timetable::resolve_stop(
  self : Timetable,
  query : String,
) -> StopInfo raise FeedError {
  let matches = self.ranked_stops(query)
  guard matches is [(rank, stop), ..] else {
    raise Invalid(
      "No station or platform matches " + Json::string(query).stringify(),
    )
  }
  if matches.length() > 1 && matches[1].0 == rank {
    raise Invalid(
      "Ambiguous stop " +
      Json::string(query).stringify() +
      ": " +
      Json::string(stop.stop_id).stringify() +
      " and " +
      Json::string(matches[1].1.stop_id).stringify() +
      " both match. Use --find-stop to list candidates, then query by stop ID.",
    )
  }
  stop
}

///|
fn Timetable::ranked_stops(
  self : Timetable,
  query : String,
) -> Array[(Int32, StopInfo)] raise FeedError {
  let text = query.trim().to_owned()
  guard !text.is_empty() else {
    raise Invalid("Stop search requires a name or ID")
  }
  let needle = text.to_lower()
  let matches : Array[(Int32, StopInfo)] = []
  for id, info in self.locations {
    if info.location_type != "0" && info.location_type != "1" {
      continue
    }
    if id == text {
      matches.push((0, info))
      continue
    }
    let name = info.stop_name.to_lower()
    if name.contains(needle) {
      matches.push((if name == needle { 1 } else { 2 }, info))
    }
  }
  matches.sort_by((a, b) => {
    if a.0 == b.0 {
      a.1.stop_id[:].lexical_compare(b.1.stop_id[:])
    } else {
      a.0.compare(b.0)
    }
  })
  matches
}

///|
/// Return active calendar service IDs in lexical order, including services
/// whose trips do not pick up passengers at the requested network's stops.
pub fn Timetable::active_service_ids(
  self : Timetable,
  service_date : String,
) -> Array[String] raise FeedError {
  let date = day(service_date, "service_date")
  let ids = []
  for id, service in self.services {
    if service.active(date) {
      ids.push(id)
    }
  }
  ids.sort_by((a, b) => a[:].lexical_compare(b[:]))
  ids
}

///|
priv struct Trip {
  route : String
  route_label : String
  direction : Int32?
  service : String
  headsign : String
  visits : Array[Visit]
}

///|
priv struct Visit {
  sequence : Int32
  line : Int32
  arrival : Int32?
  departure : Int32?
}

///|
fn Trip::check_order(self : Trip, id : String) -> Unit raise FeedError {
  self.visits.sort_by((a, b) => a.sequence.compare(b.sequence))
  let mut previous_sequence = -1
  let mut previous_time : Int32? = None
  for visit in self.visits {
    if visit.sequence == previous_sequence {
      raise Invalid(
        "stop_times.txt:\{visit.line}: duplicate trip_id/stop_sequence for \{id}",
      )
    }
    previous_sequence = visit.sequence
    let (first, last) = match (visit.arrival, visit.departure) {
      (Some(a), Some(d)) => (a, d)
      (Some(t), None) | (None, Some(t)) => (t, t)
      (None, None) => continue
    }
    if previous_time is Some(previous) && first < previous {
      raise Invalid(
        "stop_times.txt:\{visit.line}: trip \{id} goes backwards at stop_sequence \{visit.sequence}",
      )
    }
    previous_time = Some(last)
  }
}

///|
/// Build a station index from decoded GTFS Schedule text files.
pub fn load(files : Map[String, String]) -> Timetable raise FeedError {
  if files.contains("frequencies.txt") {
    if !table(files, "frequencies.txt", ["trip_id"]).rows.is_empty() {
      raise Invalid("frequencies.txt: frequency-based trips are unsupported")
    }
  }
  let service_index = services(files)
  let locations = table(files, "stops.txt", ["stop_id"])
  let stops : Map[String, Array[Departure]] = Map([])
  let details : Map[String, StopInfo] = Map([])
  for row in locations.rows {
    let id = locations.id(row, "stop_id")
    if stops.contains(id) {
      raise Invalid("stops.txt:\{row.line}: duplicate stop_id \{id}")
    }
    stops[id] = []
    let kind = locations.field(row, "location_type")
    let location_type = match kind {
      "" => "0"
      "0" | "1" | "2" | "3" | "4" => kind
      _ => raise Invalid("stops.txt:\{row.line}: invalid location_type \{kind}")
    }
    details[id] = {
      stop_id: id,
      stop_name: locations.field(row, "stop_name"),
      parent_station: locations.field(row, "parent_station"),
      platform_code: locations.field(row, "platform_code"),
      location_type,
    }
  }
  // Resolve after all IDs have been read: GTFS rows can appear in any order.
  let platform_parents : Map[String, String] = Map([])
  for row in locations.rows {
    let id = locations.field(row, "stop_id")
    let info = details[id]
    let kind = info.location_type
    let parent = info.parent_station
    if parent.is_empty() {
      if kind == "2" || kind == "3" || kind == "4" {
        raise Invalid("stops.txt:\{row.line}: missing parent_station for \{id}")
      }
      continue
    }
    let expected = if kind == "4" { "0" } else { "1" }
    if kind == "1" ||
      details.get(parent).map(p => p.location_type) != Some(expected) {
      raise Invalid(
        "stops.txt:\{row.line}: invalid parent_station \{parent} for \{id}",
      )
    }
    if kind == "0" {
      platform_parents[id] = parent
    }
  }
  let routes : Map[String, String]? = if files.contains("routes.txt") {
    let source = table(files, "routes.txt", ["route_id"])
    let labels = Map([])
    for row in source.rows {
      let id = source.id(row, "route_id")
      if labels.contains(id) {
        raise Invalid("routes.txt:\{row.line}: duplicate route_id \{id}")
      }
      let short_name = source.field(row, "route_short_name")
      let long_name = source.field(row, "route_long_name")
      labels[id] = if !short_name.trim().is_empty() {
        short_name
      } else if !long_name.trim().is_empty() {
        long_name
      } else {
        id
      }
    }
    Some(labels)
  } else {
    None
  }
  let journeys = table(files, "trips.txt", ["trip_id", "route_id", "service_id"])
  let trips : Map[String, Trip] = Map([])
  for row in journeys.rows {
    let id = journeys.id(row, "trip_id")
    let service = journeys.id(row, "service_id")
    if !service_index.contains(service) {
      raise Invalid("trips.txt:\{row.line}: unknown service \{service}")
    }
    if trips.contains(id) {
      raise Invalid("trips.txt:\{row.line}: duplicate trip_id \{id}")
    }
    let route = journeys.id(row, "route_id")
    let route_label = match routes {
      None => route
      Some(labels) =>
        match labels.get(route) {
          None => raise Invalid("trips.txt:\{row.line}: unknown route \{route}")
          Some(label) => label
        }
    }
    let direction = match journeys.field(row, "direction_id") {
      "" => None
      "0" => Some(0)
      "1" => Some(1)
      _ =>
        raise Invalid(
          "trips.txt:\{row.line}: invalid direction_id for trip \{id}",
        )
    }
    trips[id] = {
      route,
      route_label,
      direction,
      service,
      headsign: journeys.field(row, "trip_headsign"),
      visits: [],
    }
  }
  let times = table(files, "stop_times.txt", [
    "trip_id", "stop_id", "stop_sequence", "departure_time",
  ])
  for row in times.rows {
    let ctx = "stop_times.txt:\{row.line}"
    let trip_id = times.id(row, "trip_id")
    guard trips.get(trip_id) is Some(trip) else {
      raise Invalid("\{ctx}: unknown trip \{trip_id}")
    }
    if times.field(row, "location_group_id") != "" {
      raise Invalid(
        "\{ctx}: location_group_id is unsupported in fixed-stop queries",
      )
    }
    if times.field(row, "location_id") != "" {
      raise Invalid("\{ctx}: location_id is unsupported in fixed-stop queries")
    }
    let stop_id = times.id(row, "stop_id")
    guard stops.get(stop_id) is Some(board) else {
      raise Invalid("\{ctx}: unknown stop \{stop_id}")
    }
    if details[stop_id].location_type != "0" {
      raise Invalid(
        "\{ctx}: stop_id \{stop_id} must identify a stop or platform",
      )
    }
    let sequence = decimal(times.field(row, "stop_sequence")[:], ctx)
    if times.field(row, "start_pickup_drop_off_window") != "" ||
      times.field(row, "end_pickup_drop_off_window") != "" {
      raise Invalid("\{ctx}: on-demand windows are unsupported")
    }
    let pickup = match times.field(row, "pickup_type") {
      "" | "0" => 0
      "1" => 1
      "2" => 2
      "3" => 3
      _ => raise Invalid("\{ctx}: invalid pickup_type")
    }
    let time = times.field(row, "departure_time")
    let departure = optional_seconds(time, ctx + ": departure_time")
    let arrival = optional_seconds(
      times.field(row, "arrival_time"),
      ctx + ": arrival_time",
    )
    let timepoint = match times.field(row, "timepoint") {
      "" => None
      "0" => Some(0)
      "1" => {
        if arrival is None || departure is None {
          raise Invalid(
            "\{ctx}: timepoint=1 requires arrival_time and departure_time",
          )
        }
        Some(1)
      }
      _ => raise Invalid("\{ctx}: invalid timepoint")
    }
    if arrival is Some(start) && departure is Some(end) && start > end {
      raise Invalid("\{ctx}: departure_time precedes arrival_time")
    }
    trip.visits.push({ sequence, line: row.line, arrival, departure, })
    guard departure is Some(at) else { continue }
    if pickup == 1 {
      continue
    }
    let override_name = times.field(row, "stop_headsign")
    let departure : Departure = {
      stop_id,
      trip_id,
      route_id: trip.route,
      route_label: trip.route_label,
      direction_id: trip.direction,
      service_id: trip.service,
      headsign: if override_name.is_empty() {
        trip.headsign
      } else {
        override_name
      },
      stop_sequence: sequence,
      departure_time: time,
      seconds_since_start: at,
      pickup_type: pickup,
      timepoint,
    }
    board.push(departure)
    if platform_parents.get(stop_id) is Some(parent) {
      stops[parent].push(departure)
    }
  }
  for id, trip in trips {
    trip.check_order(id)
  }
  let boards = stops.map((_id, board) => {
    board.sort_by((a, b) => {
      let dt = a.seconds_since_start.compare(b.seconds_since_start)
      if dt != 0 {
        return dt
      }
      let order = a.trip_id[:].lexical_compare(b.trip_id[:])
      if order != 0 {
        order
      } else {
        a.stop_sequence.compare(b.stop_sequence)
      }
    })
    let shared_calendar = match board {
      [first, ..] if board.iter().all(d => d.service_id == first.service_id) =>
        Some(service_index[first.service_id])
      _ => None
    }
    StopBoard::{ departures: board, shared_calendar, }
  })
  { stops: boards, locations: details, services: service_index, }
}

///|
/// Query a stop/platform or all direct platforms of a station. The returned
/// stop_id identifies the boarding platform. The service-day time is inclusive.
/// An optional until_time ends the window just before that service-day time.
/// With previous=true, start at or before from_time and return the latest
/// pickups first (reverse board order, including ties).
pub fn Timetable::departures(
  self : Timetable,
  stop_id : String,
  service_date : String,
  from_time : String,
  limit~ : Int32 = 10,
  route_id? : String,
  direction_id? : Int32,
  until_time? : String,
  regular_pickup_only~ : Bool = false,
  previous~ : Bool = false,
) -> Array[Departure] raise FeedError {
  guard self.stops.get(stop_id) is Some(index) else {
    raise Invalid("Unknown stop_id: " + stop_id)
  }
  if limit < 0 {
    raise Invalid("limit must be nonnegative")
  }
  let date = day(service_date, "service_date")
  let at = seconds(from_time, "from_time")
  if direction_id is Some(direction) {
    if direction != 0 && direction != 1 {
      raise Invalid("direction_id must be 0 or 1")
    }
    if route_id is None {
      raise Invalid("direction_id requires route_id")
    }
  }
  let end = match until_time {
    Some(value) => {
      if previous {
        raise Invalid("until_time cannot be combined with previous")
      }
      let end = seconds(value, "until_time")
      if end < at {
        raise Invalid("until_time precedes from_time")
      }
      Some(end)
    }
    None => None
  }
  if index.shared_calendar is Some(calendar) && !calendar.active(date) {
    return []
  }
  let board = index.departures
  // Integer seconds: the first departure strictly after at is the lower
  // bound for at + 1. Its predecessor includes ties at the reference time.
  let boundary = if previous { at + 1 } else { at }
  let mut low = 0
  let mut high = board.length()
  while low < high {
    let mid = low + (high - low) / 2
    if board[mid].seconds_since_start < boundary {
      low = mid + 1
    } else {
      high = mid
    }
  }
  let result = []
  let mut i = if previous { low - 1 } else { low }
  let step = if previous { -1 } else { 1 }
  while i >= 0 && i < board.length() && result.length() < limit {
    let dep = board[i]
    i += step
    if end is Some(bound) && dep.seconds_since_start >= bound {
      break
    }
    if route_id is Some(route) && dep.route_id != route {
      continue
    }
    if direction_id is Some(_) && dep.direction_id != direction_id {
      continue
    }
    if regular_pickup_only && dep.pickup_type != 0 {
      continue
    }
    if index.shared_calendar is Some(_) ||
      self.services[dep.service_id].active(date) {
      result.push(dep)
    }
  }
  result
}
