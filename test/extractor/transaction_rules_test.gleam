import extractor/csv/csv_extractor
import extractor/csv/csv_extractor_config
import extractor/extractor
import extractor/text/text_extractor
import extractor/text/text_extractor_config
import gleam/dict
import gleam/option.{None}
import gleeunit/should
import input_loader/input_file
import yaml/yaml

fn input(content: String, title: String) {
  input_file.InputFile(
    loader: "test",
    name: "name",
    title:,
    content:,
    progress: 0,
    total_files: None,
  )
}

// A bank statement as it comes out of a PDF: the subject starts between the
// dates and the amount, continues on indented lines, and the IBAN is broken
// over two lines.
const statement =
  "Kontonummer 1234567890
alter Kontostand vom 01.01.2024 100,00 H
01.02. 01.02. Lastschrift Alpenverein 12,50 S
              Mitgliedsbeitrag 2024
              IBAN DE89 3704 0044
              0532 0130 00

03.02. 03.02. Gutschrift Arbeitgeber 1.000,00 H
              Gehalt Januar

neuer Kontostand vom 28.02.2024 1.087,50 H
"

const text_config =
  "
name: test bank
sheet:
  regexes:
    - Kontonummer (?<an>[0-9]{10})
  values:
    account: '{an}'
transaction_areas:
  start:
    regex: (alter Kontostand vom).*$
    split: after
  end:
    regex: ^.*(neuer Kontostand vom)
    split: before
  subarea:
    start: '[0-9]{2}\\.[0-9]{2}\\. +[0-9]{2}\\.[0-9]{2}\\.'
    end: \\n\\n
transaction:
  - name: date, amount and subject
    regexes:
      - (?<bd>[0-9]{2}\\.[0-9]{2}\\.) +[0-9]{2}\\.[0-9]{2}\\. +(?<line1>.+) +(?<a>[0-9\\.]*,[0-9]{2}) (?<as>[HS])
      - optional: true
        regex: '^ +(?<lines>[^ \\n].*[^ \\n])$'
    values:
      date: '{bd}'
      amount: '{a|amount(de)|sign(as,H,S)} EUR'
      subject: '{line1} {lines|concat( )}'
  - name: iban
    regexes:
      - on: '{subject|r( ,)}'
        regex: IBAN(?<iban>[A-Z]{2}[0-9]{20})
    values:
      iban: '{iban}'
"

fn text_extractor_from(config: String) {
  let assert Ok([config]) =
    yaml.parse_string(config, text_extractor_config.decoder())
  text_extractor.new(config)
}

pub fn text_transaction_rules_test() {
  let extractor = text_extractor_from(text_config)

  let assert Ok(#(_sheet, [t1, t2])) = extractor.run(input(statement, "t"))

  should.equal(dict.get(t1.values, "account"), Ok("1234567890"))
  should.equal(dict.get(t1.values, "date"), Ok("01.02."))
  should.equal(dict.get(t1.values, "amount"), Ok("-12.50 EUR"))
  should.equal(
    dict.get(t1.values, "subject"),
    Ok(
      "Lastschrift Alpenverein Mitgliedsbeitrag 2024 IBAN DE89 3704 0044 0532 0130 00",
    ),
  )
  should.equal(dict.get(t1.values, "iban"), Ok("DE89370400440532013000"))
  should.equal(t1.applied_rules, ["iban", "date, amount and subject"])

  should.equal(dict.get(t2.values, "amount"), Ok("1000.00 EUR"))
  should.equal(
    dict.get(t2.values, "subject"),
    Ok("Gutschrift Arbeitgeber Gehalt Januar"),
  )
  // the iban rule does not match, so it is skipped
  should.equal(dict.get(t2.values, "iban"), Error(Nil))
}

pub fn template_on_with_same_rule_captures_test() {
  // `on` templates can use captures of earlier regexes in the same rule,
  // so no helper variable or second rule is needed.
  let config =
    "
sheet:
  regexes: []
transaction_areas:
  start:
    regex: '[0-9]{2}\\.[0-9]{2}\\. +[0-9]{2}\\.[0-9]{2}\\.'
    split: before
  end: \\n\\n
transaction:
  regexes:
    - (?<bd>[0-9]{2}\\.[0-9]{2}\\.) +[0-9]{2}\\.[0-9]{2}\\. +(?<line1>.+) +(?<a>[0-9\\.]*,[0-9]{2}) (?<as>[HS])
    - optional: true
      regex: '^ +(?<lines>[^ \\n].*[^ \\n])$'
    - on: '{lines|concat()|r( ,)}'
      regex: IBAN(?<iban>[A-Z]{2}[0-9]{20})
  values:
    date: '{bd}'
    amount: '{a|amount(de)|sign(as,H,S)} EUR'
    iban: '{iban}'
"
  let extractor = text_extractor_from(config)
  let content =
    "01.02. 01.02. Lastschrift 12,50 S
              IBAN DE89 3704 0044
              0532 0130 00

"
  let assert Ok(#(_, [t])) = extractor.run(input(content, "t"))
  should.equal(dict.get(t.values, "iban"), Ok("DE89370400440532013000"))
}

pub fn text_transaction_missing_date_test() {
  // transaction rules are given, but none sets `date`
  let config =
    "
name: broken
sheet:
  regexes: []
transaction_areas:
  start:
    regex: '<t>'
    split: after
  end:
    regex: '</t>'
    split: before
transaction:
  regexes:
    - (?<a>[0-9]+,[0-9]{2})
  values:
    amount: '{a|amount(de)} EUR'
"
  let extractor = text_extractor_from(config)

  let assert Error(extractor.TransactionInvalid(transaction: 1, data:, error: _)) =
    extractor.run(input("<t> 12,00 </t>", "t"))
  should.equal(dict.get(data.values, "amount"), Ok("12.00 EUR"))
}

pub fn csv_transaction_rules_test() {
  let config =
    "
name: paypal
with_headers: true
sheet:
  regexes: [paypal]
  values:
    source_account: assets:checking:paypal
values:
  raw_date: Datum
  raw_amount: Brutto
  currency: Währung
  subject: Beschreibung
transaction:
  name: paypal amount
  regexes:
    raw_date: ^(?<d>.*)$
    raw_amount: ^(?<a>.*)$
    currency: ^(?<c>.*)$
  values:
    date: '{d}'
    amount: '{a|amount(de)} {c}'
"
  let assert Ok([config]) =
    yaml.parse_string(config, csv_extractor_config.decoder())
  let extractor = csv_extractor.new(config)

  let csv =
    "Datum,Brutto,Währung,Beschreibung
01.02.2024,\"-1.234,56\",EUR,Some shop"

  let assert Ok(#(_, [t])) = extractor.run(input(csv, "paypal-2024"))
  should.equal(dict.get(t.values, "date"), Ok("01.02.2024"))
  should.equal(dict.get(t.values, "amount"), Ok("-1234.56 EUR"))
  should.equal(dict.get(t.values, "subject"), Ok("Some shop"))
  should.equal(t.applied_rules, ["paypal amount"])
}

pub fn template_on_in_dict_form_test() {
  let config =
    "
sheet:
  regexes: []
transaction_areas:
  start:
    regex: '<t>'
    split: after
  end:
    regex: '</t>'
    split: before
transaction:
  - regexes:
      content: (?<d>[0-9]{2}\\.[0-9]{2}\\.) (?<a>[0-9]+,[0-9]{2}) (?<s>.*)
    values:
      date: '{d}'
      amount: '{a|amount(de)} EUR'
      subject: '{s}'
  - regexes:
      '{subject|r( ,)}': IBAN(?<iban>[A-Z]{2}[0-9]{20})
    values:
      iban: '{iban}'
"
  let extractor = text_extractor_from(config)
  let assert Ok(#(_, [t])) =
    extractor.run(input(
      "<t>01.02. 12,00 IBAN DE89 3704 0044 0532 0130 00</t>",
      "t",
    ))
  should.equal(dict.get(t.values, "iban"), Ok("DE89370400440532013000"))
}
