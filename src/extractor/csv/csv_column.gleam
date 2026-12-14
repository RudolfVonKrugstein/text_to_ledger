import decode_ext
import gleam/dynamic/decode
import gleam/option.{None, Some}

/// Specifying a column in CSV for extracting
pub type CsvColumn {
  /// The index of the column
  ByIndex(index: Int)
  /// The name (or title) of the column
  ByName(name: String)
}

pub fn decoder() -> decode.Decoder(CsvColumn) {
  decode_ext.by_shape(
    expected: "a column name or a mapping with 'index' or 'name'",
    zero: ByIndex(0),
    cases: [
      #(decode_ext.StringShape, decode.string |> decode.map(ByName)),
      #(decode_ext.MapShape, {
        use index <- decode.optional_field(
          "index",
          None,
          decode.optional(decode.int),
        )
        use name <- decode.optional_field(
          "name",
          None,
          decode.optional(decode.string),
        )
        case index, name {
          Some(index), None -> decode.success(ByIndex(index))
          None, Some(name) -> decode.success(ByName(name))
          _, _ ->
            decode.failure(
              ByIndex(0),
              "a mapping with either 'index' or 'name'",
            )
        }
      }),
    ],
  )
}
