//// Helpers for decoding config values, that can be given in different shapes.

import gleam/dynamic
import gleam/dynamic/decode
import gleam/list
import gleam/result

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
