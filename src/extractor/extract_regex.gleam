//// A regex together with the input it is applied on.

import decode_ext
import gleam/dynamic/decode
import gleam/string
import regex/regex
import template/parser/error as parse_error
import template/parser/parser
import template/template

/// What an `ExtractRegex` is matched against.
pub type On {
  /// The value of a variable (or `content`, `file.name`, `file.title`).
  OnVariable(name: String)
  /// A rendered template, i.E. `{lines|concat()|r(' ','')}`.
  /// Allows matching on cleaned up/combined values, without
  /// needing a helper variable.
  OnTemplate(template: template.Template)
}

pub type ExtractRegex {
  ExtractRegex(regex: regex.RegexWithOpts, on: On)
}

/// Parse the `on` string: when it contains a `{`, it is a template,
/// otherwise the name of a variable.
pub fn parse_on(on: String) -> Result(On, String) {
  case string.contains(on, "{") {
    False -> Ok(OnVariable(on))
    True ->
      case parser.run(on) {
        Ok(template) -> Ok(OnTemplate(template))
        Error(e) ->
          Error(
            "template \"" <> on <> "\" is invalid: " <> parse_error.to_string(e),
          )
      }
  }
}

/// A string describing `on`, i.E. for error messages.
pub fn on_string(on: On) -> String {
  case on {
    OnVariable(name) -> name
    OnTemplate(template) -> template.input
  }
}

/// Decode `on` from a string (see `parse_on`).
pub fn on_decoder() -> decode.Decoder(On) {
  use on <- decode.then(decode.string)
  case parse_on(on) {
    Ok(on) -> decode.success(on)
    Error(msg) -> decode.failure(OnVariable(on), msg)
  }
}

pub fn decoder(default_on: String) -> decode.Decoder(ExtractRegex) {
  let assert Ok(zero) = regex.compile_with_default_opts("")

  decode_ext.by_shape(
    expected: "a regex or a mapping with 'regex'",
    zero: ExtractRegex(regex: zero, on: OnVariable(default_on)),
    cases: [
      #(
        decode_ext.StringShape,
        regex.regex_opt_decoder()
          |> decode.map(fn(regex) {
            ExtractRegex(regex:, on: OnVariable(default_on))
          }),
      ),
      #(decode_ext.MapShape, {
        use on <- decode.optional_field(
          "on",
          OnVariable(default_on),
          on_decoder(),
        )

        use regex <- decode.then(regex.regex_opt_decoder())

        decode.success(ExtractRegex(regex:, on:))
      }),
    ],
  )
}
