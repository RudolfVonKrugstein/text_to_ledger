import gleam/dynamic
import gleam/dynamic/decode
import gleeunit/should
import template/parser/error
import template/parser/parser

fn error_string(template: String) -> String {
  let assert Error(e) = parser.run(template)
  error.to_string(e)
}

pub fn missing_closing_brace_test() {
  should.equal(
    error_string("{a"),
    "template ends unexpectedly, missing '}' or ')'?",
  )
}

pub fn missing_modifier_name_test() {
  should.equal(
    error_string("{a|}"),
    "expected a modifier name, found '}' at position 4",
  )
}

pub fn two_variable_names_test() {
  should.equal(error_string("{a b}"), "expected '}', found 'b' at position 4")
}

pub fn decode_template_error_test() {
  let assert Error([decode.DecodeError(expected:, ..)]) =
    decode.run(dynamic.string("x {}"), parser.decode_template())
  should.equal(
    expected,
    "template \"x {}\" is invalid: expected a variable name, found '}' at position 4",
  )
}
