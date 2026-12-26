import cli/test_extractor_command.{Ambiguous, Matched, NoMatch}
import extractor/text/text_extractor
import extractor/text/text_extractor_config
import gleam/option.{None}
import gleam/string
import gleeunit/should
import input_loader/input_file
import yaml/yaml

fn extractor(config: String) {
  let assert Ok([config]) =
    yaml.parse_string(config, text_extractor_config.decoder())
  text_extractor.new(config)
}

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

const bank_a =
  "
name: bank a
sheet:
  regexes:
    - Bank A
transaction_areas:
  start:
    regex: '<t>'
    split: after
  end:
    regex: '</t>'
    split: before
transaction:
  name: parse
  regexes:
    - (?<d>[0-9]{2}\\.[0-9]{2}\\.) (?<a>[0-9]+,[0-9]{2}) (?<s>.*)
  values:
    date: '{d}'
    amount: '{a|amount(de)} EUR'
    subject: '{s}'
"

const bank_b =
  "
name: bank b
sheet:
  regexes:
    - Bank B
transaction_areas:
  start:
    regex: '<t>'
    split: after
"

pub fn matched_report_test() {
  let extractors = [
    #("bank a", extractor(bank_a)),
    #("bank b", extractor(bank_b)),
  ]
  let #(report, outcome) =
    test_extractor_command.report_file(
      input("Bank A <t>01.02. 12,50 Rent</t> <t>03.02. 3,00 Coffee</t>"),
      extractors,
    )

  should.equal(outcome, Matched(extractor: "bank a", transactions: 2))
  should.be_true(string.contains(report, "transaction 1/2  (rules: parse)"))
  should.be_true(string.contains(report, "│ 01.02. 12,50 Rent"))
  should.be_true(string.contains(report, "12.50 EUR"))
  should.be_true(string.contains(report, "Coffee"))
  // why bank b did not match
  should.be_true(string.contains(report, "✗ bank b"))
  should.be_true(string.contains(report, "regex did not match"))
  should.be_true(string.contains(report, "sheet rule: (unnamed)"))
  should.be_true(string.contains(report, "regex: Bank B"))
}

pub fn ambiguous_report_test() {
  let extractors = [
    #("bank a", extractor(bank_a)),
    #("bank b", extractor(bank_b)),
  ]
  let #(_, outcome) =
    test_extractor_command.report_file(
      input("Bank A Bank B <t>01.02. 12,50 Rent</t>"),
      extractors,
    )
  should.equal(outcome, Ambiguous(["bank a", "bank b"]))
}

pub fn failing_transaction_report_test() {
  let #(report, outcome) =
    test_extractor_command.report_file(
      input("Bank A <t>01.02. 12,50 Rent</t> <t>no amount here</t>"),
      [#("bank a", extractor(bank_a))],
    )

  should.equal(outcome, NoMatch)
  should.be_true(string.contains(report, "value 'date' is missing"))
  should.be_true(string.contains(report, "transaction: #2: no amount here"))
  should.be_true(string.contains(
    report,
    "failing transaction  (no rule applied)",
  ))
  should.be_true(string.contains(report, "│ no amount here"))
}
