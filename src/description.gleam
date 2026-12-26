//// A human readable description of an error (or another problem).
////
//// Every module with an error type provides a `describe` function creating
//// a `Description`, so all commands show errors the same way. How it is
//// shown (log output, editor comment, report) is up to the command.

import gleam/int
import gleam/list
import gleam/string

pub type Description {
  Description(
    /// What went wrong, in one line.
    message: String,
    /// Where it went wrong and further information, as key/value pairs.
    /// Values may span several lines.
    details: List(#(String, String)),
  )
}

pub fn new(message: String) -> Description {
  Description(message:, details: [])
}

/// Add a detail at the end.
pub fn with(d: Description, key: String, value: String) -> Description {
  Description(..d, details: list.append(d.details, [#(key, value)]))
}

/// Add details at the end.
pub fn with_all(
  d: Description,
  details: List(#(String, String)),
) -> Description {
  Description(..d, details: list.append(d.details, details))
}

/// Add details in front (i.E. the context, where the error happened).
pub fn within(d: Description, context: List(#(String, String))) -> Description {
  Description(..d, details: list.append(context, d.details))
}

/// The description as text: the message, followed by the indented details.
pub fn to_string(d: Description) -> String {
  [d.message, ..format_details(d.details, "  ")]
  |> string.join("\n")
}

/// Format details as lines `<indent>key: value`.
///
/// Further lines of a value are indented below the key. A value starting
/// with a line break (a block, like a text) starts on the next line.
pub fn format_details(
  details: List(#(String, String)),
  indent: String,
) -> List(String) {
  list.map(details, fn(detail) {
    let #(key, value) = detail
    let value = string.replace(value, "\n", "\n" <> indent <> "  ")
    case string.starts_with(value, "\n") {
      True -> indent <> key <> ":" <> value
      False -> indent <> key <> ": " <> value
    }
  })
}

/// Shorten a text to one line of at most `max` characters,
/// i.E. to show which (long) text a regex did not match.
pub fn shorten(text: String, max: Int) -> String {
  let text = string.replace(text, "\n", "⏎")
  case string.length(text) > max {
    True -> string.slice(text, 0, max) <> "…"
    False -> text
  }
}

/// The first `max` lines of a text, followed by how many lines were left out.
pub fn first_lines(text: String, max: Int) -> String {
  let lines = string.split(text, "\n")
  case list.length(lines) - max {
    left_out if left_out > 0 ->
      list.take(lines, max)
      |> list.append(["… (" <> int.to_string(left_out) <> " more lines)"])
      |> string.join("\n")
    _ -> text
  }
}

/// The first non blank line of a text, shortened, i.E. to identify
/// a transaction by the start of its text.
pub fn excerpt(text: String) -> String {
  text
  |> string.split("\n")
  |> list.map(string.trim)
  |> list.find(fn(line) { line != "" })
  |> fn(line) {
    case line {
      Ok(line) -> shorten(line, 80)
      Error(Nil) -> "(empty)"
    }
  }
}
