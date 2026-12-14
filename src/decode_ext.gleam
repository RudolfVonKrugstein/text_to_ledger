//// Helpers for decoding config values, that can be given in different shapes.

import gleam/dynamic
import gleam/dynamic/decode
import gleam/int
import gleam/list
import gleam/result
import gleam/string

/// The shape of a (YAML) value.
pub type Shape {
  StringShape
  ListShape
  MapShape
}

/// Choose the decoder by the shape of the value.
///
/// In contrast to `decode.one_of`, only the decoder for the value's shape
/// runs. So when it fails, its error is reported (i.E. "regex does not
/// compile"), not the error of the first alternative (i.E. "expected List,
/// found Dict").
///
/// If there is no decoder for the shape, the error is
/// "expected <expected>, found <shape>".
pub fn by_shape(
  expected expected: String,
  zero zero: a,
  cases cases: List(#(Shape, decode.Decoder(a))),
) -> decode.Decoder(a) {
  use data <- decode.then(decode.dynamic)

  let decoder =
    shape(data)
    |> result.try(list.key_find(cases, _))

  case decoder {
    Ok(decoder) -> decoder
    Error(Nil) -> decode.failure(zero, expected)
  }
}

fn shape(data: dynamic.Dynamic) -> Result(Shape, Nil) {
  case dynamic.classify(data) {
    "String" -> Ok(StringShape)
    "List" -> Ok(ListShape)
    "Dict" -> Ok(MapShape)
    _ -> Error(Nil)
  }
}

/// A human readable description of a decode error, i.E.
/// `rules[3].regexes.subject: regex "(a" does not compile: ...`.
///
/// `expected` of a `DecodeError` is either a type (i.E. `String` from the
/// built-in decoders, or `a regex or a list of regexes` from `by_shape`),
/// then it is shown as "expected <type>, found <type>". Or it is a message
/// from `decode.failure` (i.E. a regex that does not compile), which is
/// shown as is.
pub fn error_string(error: decode.DecodeError) -> String {
  let decode.DecodeError(expected:, found:, path:) = error
  case expected, found, list.reverse(path) {
    // a missing field has the field name as last path element
    "Field", "Nothing", [field, ..parent] ->
      location(list.reverse(parent)) <> "missing field '" <> field <> "'"
    _, _, _ ->
      location(path)
      <> case is_type(expected) {
        True ->
          "expected " <> type_name(expected) <> ", found " <> type_name(found)
        False -> expected
      }
  }
}

/// The path as `rules[0].regexes.subject: `, or nothing for the top level.
fn location(path: List(String)) -> String {
  case path {
    [] -> ""
    path -> path_string(path) <> ": "
  }
}

/// Format a decode path like `rules[0].regexes.subject`.
pub fn path_string(path: List(String)) -> String {
  list.index_fold(path, "", fn(acc, element, i) {
    case int.parse(element), i {
      Ok(_), _ -> acc <> "[" <> element <> "]"
      Error(_), 0 -> element
      Error(_), _ -> acc <> "." <> element
    }
  })
}

fn is_type(expected: String) -> Bool {
  !string.contains(expected, " ")
  || string.starts_with(expected, "a ")
  || string.starts_with(expected, "an ")
}

fn type_name(name: String) -> String {
  case name {
    "Dict" -> "a mapping"
    "List" -> "a list"
    "String" -> "a string"
    "Int" -> "an integer"
    "Float" -> "a number"
    "Bool" -> "a boolean"
    "Nil" | "Nothing" -> "nothing"
    other -> other
  }
}
