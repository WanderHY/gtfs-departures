///|
pub(all) suberror FeedError {
  Invalid(String)
}

///|
fn decimal(value : StringView, context : String) -> Int32 raise FeedError {
  if value.is_empty() || value.iter().any(ch => ch < '0' || ch > '9') {
    raise Invalid("\{context}: expected decimal digits")
  }
  @string.parse_int(value, radix=10) catch {
    _ => raise Invalid("\{context}: integer out of range")
  }
}

///|
/// Service-day time has one or two hour digits and may extend past midnight.
fn seconds(value : String, context : String) -> Int32 raise FeedError {
  let parts = value.split(":").collect()
  guard parts is [h, m, s] &&
    h.length() <= 2 &&
    m.length() == 2 &&
    s.length() == 2 else {
    raise Invalid("\{context}: expected H:MM:SS or HH:MM:SS")
  }
  let hour = decimal(h, context)
  let minute = decimal(m, context)
  let second = decimal(s, context)
  if minute >= 60 || second >= 60 {
    raise Invalid("\{context}: invalid minute or second")
  }
  hour * 3600 + minute * 60 + second
}

///|
priv struct Day {
  stamp : Int32
  weekday : Int32
}

///|
fn optional_seconds(value : String, context : String) -> Int32? raise FeedError {
  if value.is_empty() {
    None
  } else {
    Some(seconds(value, context))
  }
}

///|
fn day(value : String, context : String) -> Day raise FeedError {
  if value.length() != 8 {
    raise Invalid("\{context}: expected YYYYMMDD")
  }
  let stamp = decimal(value[:], context)
  let year = stamp / 10000
  let month = stamp / 100 % 100
  let date = stamp % 100
  if year < 1 || month < 1 || month > 12 {
    raise Invalid("\{context}: invalid date")
  }
  let leap = year % 4 == 0 && (year % 100 != 0 || year % 400 == 0)
  let lengths = [
    31,
    if leap {
      29
    } else {
      28
    },
    31,
    30,
    31,
    30,
    31,
    31,
    30,
    31,
    30,
    31,
  ]
  if date < 1 || date > lengths[month - 1] {
    raise Invalid("\{context}: invalid day of month")
  }
  // Gregorian weekday (Sakamoto), shifted to Monday = 0.
  let y = if month < 3 { year - 1 } else { year }
  let offsets = [0, 3, 2, 5, 0, 3, 5, 1, 4, 6, 2, 4]
  let weekday = (y + y / 4 - y / 100 + y / 400 + offsets[month - 1] + date + 6) %
    7
  { stamp, weekday, }
}

///|
priv struct Service {
  first : Int32
  last : Int32
  weekdays : Array[Bool]
  exceptions : Map[Int32, Bool]
}

///|
fn Service::empty() -> Service {
  { first: 0, last: 0, weekdays: [], exceptions: Map([]), }
}

///|
fn Service::active(self : Service, date : Day) -> Bool {
  match self.exceptions.get(date.stamp) {
    Some(active) => active
    None =>
      date.stamp >= self.first &&
      date.stamp <= self.last &&
      self.weekdays[date.weekday]
  }
}
