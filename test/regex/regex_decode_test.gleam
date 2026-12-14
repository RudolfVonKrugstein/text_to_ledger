import gleam/dynamic
import gleam/dynamic/decode
import gleeunit/should
import regex/regex

pub fn regex_compile_error_message_test() {
  let assert Error([decode.DecodeError(expected:, ..)]) =
    decode.run(dynamic.string("a[b"), regex.regex_decoder())
  should.equal(
    expected,
    "regex \"a[b\" does not compile: missing terminating ] for character class (at position 3)",
  )
}
