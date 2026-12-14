import cli/config/config
import decode_ext
import gleam/dynamic/decode
import gleeunit/should
import yaml/yaml

fn error_string(yaml: String) -> String {
  let assert Error(e) = yaml.parse_string(yaml, config.decoder())
  yaml.error_string(e)
}

pub fn path_string_test() {
  should.equal(
    decode_ext.path_string(["rules", "0", "regexes", "subject"]),
    "rules[0].regexes.subject",
  )
  should.equal(decode_ext.path_string(["0", "a"]), "[0].a")
  should.equal(decode_ext.path_string([]), "")
}

pub fn message_error_test() {
  should.equal(
    decode_ext.error_string(
      decode.DecodeError(
        expected: "split must be 'before' or 'after', not 'x'",
        found: "Dict",
        path: ["extractors", "0", "transaction_areas", "start"],
      ),
    ),
    "extractors[0].transaction_areas.start: split must be 'before' or 'after', not 'x'",
  )
}

pub fn invalid_regex_test() {
  should.equal(
    error_string(
      "extractors: []\ninputs: []\nrules:\n  - regexes: {subject: '(?<x>a'}",
    ),
    "rules[0].regexes.subject: regex \"(?<x>a\" does not compile: missing closing parenthesis (at position 6)",
  )
}

pub fn missing_field_test() {
  should.equal(
    error_string("extractors: []\ninputs: []\nrules:\n  - values: {a: b}"),
    "rules[0]: missing field 'regexes'",
  )
  should.equal(
    error_string("extractors: []\nrules: []"),
    "missing field 'inputs'",
  )
}

pub fn wrong_type_test() {
  should.equal(
    error_string("extractors: []\ninputs: []\nrules: 3"),
    "rules: expected a list, found an integer",
  )
  should.equal(
    error_string("extractors: []\ninputs: {}\nrules: []"),
    "inputs: expected a list, found a mapping",
  )
}

pub fn yaml_syntax_error_test() {
  should.equal(
    error_string("a: 1\nb: [1,\nc: 2"),
    "YAML syntax error at line 3, column 5: Unfinished flow collection",
  )
}
