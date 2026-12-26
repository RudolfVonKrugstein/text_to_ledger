import cli/common
import cli/config/config
import cli/error
import description
import gleam/list
import gleam/option.{None}
import gleam/string
import gleeunit/should
import input_loader/input_file
import yaml/yaml

fn input(content: String) {
  input_file.InputFile(
    loader: "test",
    name: "statement.txt",
    title: "statement.txt",
    content:,
    progress: 0,
    total_files: None,
  )
}

fn config(rules: String) -> config.Config {
  let assert Ok([config]) = yaml.parse_string("
inputs: []
extractors:
  - type: text
    name: bank a
    sheet:
      regexes: [Bank A]
      values:
        account: '1'
    transaction_areas:
      start: {regex: '<t>', split: after}
      end: {regex: '</t>', split: before}
    transaction:
      regexes:
        - (?<d>[0-9]{2}\\.[0-9]{2}\\.[0-9]{4}) (?<a>[0-9]+,[0-9]{2}) (?<s>.*)
      values:
        date: '{d}'
        amount: '{a|amount(de)} EUR'
        subject: '{s}'
  - type: text
    sheet:
      regexes: [Bank B]
    transaction_areas:
      start: {regex: '<t>', split: after}
rules:
" <> rules, config.decoder())
  config
}

fn describe(content: String, rules: String) -> String {
  let assert Error(e) = common.extract_from_file(input(content), config(rules))
  error.describe(error.ExtractFromFileError(input(content), e))
  |> description.to_string
}

pub fn no_extractor_matched_test() {
  let text = describe("nothing", "  []")
  let lines = string.split(text, "\n")

  should.equal(list.first(lines), Ok("no extractor matched the file"))
  should.be_true(list.contains(lines, "  file: statement.txt"))
  // every extractor by name (or position), with its reason
  should.be_true(list.contains(lines, "  extractor bank a: regex did not match"))
  should.be_true(list.contains(
    lines,
    "  extractor #2 (unnamed): regex did not match",
  ))
  should.be_true(list.contains(lines, "      regex: Bank B"))
}

pub fn rule_error_has_transaction_and_rule_test() {
  let text =
    describe(
      "Bank A <t>01.02.2024 12,00 Rent</t> <t>02.02.2024 3,00 Coffee</t>",
      "
  - name: rent
    regexes: {subject: Rent}
    values: {payee: L, source_account: a, target_account: b}
  - name: overwrite
    regexes: {subject: Coffee}
    values: {subject: x}
",
    )

  should.be_true(string.starts_with(
    text,
    "rule failed: rule would overwrite existing values
  file: statement.txt
  loader: test
  transaction: #2: 02.02.2024 3,00 Coffee
  rule: overwrite
  overwritten values: subject",
  ))
  should.be_true(string.contains(text, "\n    subject: Coffee"))
}

pub fn transaction_data_error_test() {
  let text = describe("Bank A <t>01.02.2024 12,00 Rent</t>", "  []")

  should.be_true(string.starts_with(
    text,
    "invalid transaction: value 'payee' is missing
  file: statement.txt
  loader: test
  transaction: #1: 01.02.2024 12,00 Rent",
  ))
  should.be_true(string.contains(text, "applied rules: (none)"))
}
