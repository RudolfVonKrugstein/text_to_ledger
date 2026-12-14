import extractor/csv/csv_column
import gleam/dynamic/decode
import gleeunit/should
import regex/split_regex
import rule/rule
import yaml/yaml

fn decode_errors(yaml: String, decoder: decode.Decoder(a)) {
  let assert Error(yaml.UnableToDecode(errors)) =
    yaml.parse_string(yaml, decoder)
  errors
}

pub fn invalid_regex_in_mapping_form_test() {
  // used to be reported as "expected List, found Dict"
  should.equal(decode_errors("regexes: {subject: '(?<x>a'}", rule.decoder()), [
    decode.DecodeError(
      expected: "regex \"(?<x>a\" does not compile: missing closing parenthesis (at position 6)",
      found: "String",
      path: ["regexes", "subject"],
    ),
  ])
}

pub fn invalid_regex_in_list_form_test() {
  should.equal(
    decode_errors("regexes: [ok, {on: subject, regex: 'a[b'}]", rule.decoder()),
    [
      decode.DecodeError(
        expected: "regex \"a[b\" does not compile: missing terminating ] for character class (at position 3)",
        found: "String",
        path: ["regexes", "1", "regex"],
      ),
    ],
  )
}

pub fn invalid_rule_in_rule_list_test() {
  // the error of the rule, not "expected Dict, found List"
  should.equal(
    decode_errors("- regexes: [a]\n- values: {a: b}", rule.list_decoder()),
    [
      decode.DecodeError(expected: "Field", found: "Nothing", path: [
        "1",
        "regexes",
      ]),
    ],
  )
}

pub fn wrong_shape_test() {
  should.equal(decode_errors("regexes: 12", rule.decoder()), [
    decode.DecodeError(
      expected: "a list of regexes or a mapping from values to regexes",
      found: "Int",
      path: ["regexes"],
    ),
  ])
}

pub fn invalid_split_test() {
  should.equal(decode_errors("{regex: a, split: afer}", split_regex.decoder()), [
    decode.DecodeError(
      expected: "split must be 'before' or 'after', not 'afer'",
      found: "Dict",
      path: [],
    ),
  ])
}

pub fn csv_column_test() {
  should.equal(
    yaml.parse_string("Datum", csv_column.decoder()),
    Ok([
      csv_column.ByName("Datum"),
    ]),
  )
  should.equal(
    yaml.parse_string("{index: 2}", csv_column.decoder()),
    Ok([
      csv_column.ByIndex(2),
    ]),
  )
  should.equal(decode_errors("{index: 2, name: Datum}", csv_column.decoder()), [
    decode.DecodeError(
      expected: "a mapping with either 'index' or 'name'",
      found: "Dict",
      path: [],
    ),
  ])
}
