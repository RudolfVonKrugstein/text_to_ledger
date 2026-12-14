//// Wrapper around regexp.Regexp to also save the original regex string.

import decode_ext
import gleam/dynamic/decode
import gleam/int
import gleam/regexp
import gleam/result

/// Regex, a `regexp.Regexp` with the original string.
pub type Regex {
  Regex(regexp: regexp.Regexp, original: String)
}

/// Regex with an extra parameter, defining that the match might be optional.
pub type RegexWithOpts {
  RegexWithOpts(regex: regexp.Regexp, original: String, optional: Bool)
}

/// compile a regex
pub fn compile(regex: String) {
  use compiled <- result.try(regexp.compile(regex, regexp.Options(False, True)))
  Ok(Regex(compiled, regex))
}

/// compile a `RegexWithOpts`
pub fn compile_with_opts(regex: String, optional: Bool) {
  use compiled <- result.try(regexp.compile(regex, regexp.Options(False, True)))
  Ok(RegexWithOpts(compiled, regex, optional))
}

/// compile a `RegexWithOpts`, setting optional to False.
pub fn compile_with_default_opts(regex: String) {
  use compiled <- result.try(regexp.compile(regex, regexp.Options(False, True)))
  Ok(RegexWithOpts(compiled, regex, False))
}

/// A human readable description of a regex compile error.
pub fn compile_error_string(
  regex: String,
  error: regexp.CompileError,
) -> String {
  "regex \""
  <> regex
  <> "\" does not compile: "
  <> error.error
  <> " (at position "
  <> int.to_string(error.byte_index)
  <> ")"
}

/// Decode a regex from a dyanmic
pub fn regex_decoder() {
  use regex <- decode.then(decode.string)
  case compile(regex) {
    Error(e) -> {
      let assert Ok(zero) = compile("")
      decode.failure(zero, compile_error_string(regex, e))
    }
    Ok(regex) -> decode.success(regex)
  }
}

/// Decode a regexp.Regexp from a dynamic
pub fn regexp_decoder() {
  use regex <- decode.then(decode.string)
  case regexp.compile(regex, regexp.Options(False, True)) {
    Error(e) -> {
      let assert Ok(zero) = regexp.compile("", regexp.Options(False, True))
      decode.failure(zero, compile_error_string(regex, e))
    }
    Ok(regex) -> decode.success(regex)
  }
}

/// Decode a RegexWithOpts from a dynamic
pub fn regex_opt_decoder() {
  let compile_decode = fn(plain: String, optional: Bool) {
    case compile_with_opts(plain, optional) {
      Ok(r) -> decode.success(r)
      Error(e) -> {
        let assert Ok(zero) = compile_with_default_opts("")
        decode.failure(zero, compile_error_string(plain, e))
      }
    }
  }

  let assert Ok(zero) = compile_with_default_opts("")

  decode_ext.by_shape(
    expected: "a regex or a mapping with 'regex'",
    zero:,
    cases: [
      #(decode_ext.StringShape, {
        // plain regex as string
        use plain <- decode.then(decode.string)
        compile_decode(plain, False)
      }),
      #(decode_ext.MapShape, {
        use regex <- decode.field("regex", regex_decoder())
        use optional <- decode.optional_field("optional", False, decode.bool)
        decode.success(RegexWithOpts(regex.regexp, regex.original, optional))
      }),
    ],
  )
}
