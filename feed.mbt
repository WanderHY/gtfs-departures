///|
priv struct Table {
  name : String
  columns : Map[String, Int32]
  rows : Array[@wayfarer.CsvRow]
}

///|
fn table(
  files : Map[String, String],
  name : String,
  required : Array[String],
) -> Table raise FeedError {
  guard files.get(name) is Some(text) else {
    raise Invalid("Missing file: " + name)
  }
  let parsed = match @wayfarer.parse_csv(text) {
    Ok(table) => table
    Err(error) => {
      let message = match error {
        EmptyDocument => "empty CSV"
        DuplicateHeader(name~, column~) =>
          "duplicate header \{Json::string(name).stringify()} at field \{column}"
        EmptyHeader(line~, column~) =>
          "empty header at line \{line}, field \{column}"
        UnexpectedQuote(line~, column~) =>
          "unexpected quote at line \{line}, column \{column}"
        CharactersAfterQuote(line~, column~) =>
          "unexpected character after closing quote at line \{line}, column \{column}"
        UnterminatedQuote(line~, column~) =>
          "unclosed quote starting at line \{line}, column \{column}"
        RowWidthMismatch(line~, expected~, actual~) =>
          "record starting at line \{line} has \{actual} fields, expected \{expected}"
        InvalidLineEnding(line~, column~) =>
          "expected LF after CR at line \{line}, column \{column}"
      }
      raise Invalid("\{name}: \{message}")
    }
  }
  let columns : Map[String, Int32] = Map([])
  for i, header in parsed.headers {
    columns[header] = i
  }
  for field in required {
    if !columns.contains(field) {
      raise Invalid("\{name}: missing column \{field}")
    }
  }
  { name, columns, rows: parsed.rows, }
}

///|
fn Table::field(self : Table, row : @wayfarer.CsvRow, field : String) -> String {
  match self.columns.get(field) {
    Some(i) => row.cells[i]
    None => ""
  }
}

///|
fn Table::id(
  self : Table,
  row : @wayfarer.CsvRow,
  field : String,
) -> String raise FeedError {
  let value = self.field(row, field)
  if value.trim().is_empty() {
    raise Invalid("\{self.name}:\{row.line}: empty \{field}")
  }
  value
}

///|
fn services(
  files : Map[String, String],
) -> Map[String, Service] raise FeedError {
  let result : Map[String, Service] = Map([])
  if !files.contains("calendar.txt") && !files.contains("calendar_dates.txt") {
    raise Invalid("Expected calendar.txt or calendar_dates.txt")
  }
  if files.contains("calendar.txt") {
    let days = [
      "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday",
    ]
    let required = ["service_id", "start_date", "end_date"]
    required.append(days)
    let t = table(files, "calendar.txt", required)
    for row in t.rows {
      let id = t.id(row, "service_id")
      let ctx = "\{t.name}:\{row.line}"
      if result.contains(id) {
        raise Invalid("\{ctx}: duplicate service_id \{id}")
      }
      let first = day(t.field(row, "start_date"), ctx).stamp
      let last = day(t.field(row, "end_date"), ctx).stamp
      if first > last {
        raise Invalid("\{ctx}: end_date precedes start_date")
      }
      let weekdays = []
      for name in days {
        match t.field(row, name) {
          "0" => weekdays.push(false)
          "1" => weekdays.push(true)
          _ => raise Invalid("\{ctx}: expected 0 or 1 for \{name}")
        }
      }
      result[id] = { first, last, weekdays, exceptions: Map([]), }
    }
  }
  if files.contains("calendar_dates.txt") {
    let t = table(files, "calendar_dates.txt", [
      "service_id", "date", "exception_type",
    ])
    for row in t.rows {
      let id = t.id(row, "service_id")
      let ctx = "\{t.name}:\{row.line}"
      let date = day(t.field(row, "date"), ctx)
      let active = match t.field(row, "exception_type") {
        "1" => true
        "2" => false
        _ => raise Invalid("\{ctx}: expected exception_type 1 or 2")
      }
      let service = result.get_or_init(id, Service::empty)
      if service.exceptions.contains(date.stamp) {
        raise Invalid("\{ctx}: duplicate service_id/date")
      }
      service.exceptions[date.stamp] = active
    }
  }
  result
}
