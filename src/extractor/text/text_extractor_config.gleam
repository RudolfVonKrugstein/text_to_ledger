import gleam/dynamic/decode
import gleam/option.{type Option, None}
import regex/area_regex
import rule/rule

/// Configuration for a text extractor.
pub type TextExtractorConfig {
  TextExtractorConfig(
    /// The name
    name: Option(String),
    /// Global/sheet data
    sheet: rule.Rule,
    /// The areas where each contains a transaction
    transaction_areas: area_regex.AreaRegex,
    /// Rules applied to each transaction, to parse the raw
    /// transaction text into `date`, `amount`, `subject`, ...
    transaction: List(rule.Rule),
  )
}

pub fn decoder() -> decode.Decoder(TextExtractorConfig) {
  use name <- decode.optional_field(
    "name",
    None,
    decode.optional(decode.string),
  )
  use sheet <- decode.field("sheet", rule.decoder())
  use transaction_areas <- decode.field(
    "transaction_areas",
    area_regex.decoder(),
  )
  use transaction <- decode.optional_field(
    "transaction",
    [],
    rule.list_decoder(),
  )
  decode.success(TextExtractorConfig(
    name:,
    sheet:,
    transaction_areas:,
    transaction:,
  ))
}
