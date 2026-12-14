import bigi
import data/date
import data/ledger
import data/money
import gleam/option.{None, Some}
import gleeunit/should
import input_loader/input_file
import yaml/yaml

pub fn to_string_test() {
  let entry =
    ledger.LedgerEntry(
      input: Some(input_file.InputFile(
        loader: "loader",
        name: "name",
        title: "title",
        content: "content",
        progress: 0,
        total_files: Some(1),
      )),
      file: None,
      date: date.Date(2025, 2, 1),
      payee: "payee",
      comment: "comment",
      lines: [
        ledger.LedgerEntryLine(
          account: "source_account",
          amount: money.Money(
            amount: bigi.from_int(123),
            decimal_pos: 2,
            currency: "EUR",
          ),
          comment: "comment1",
        ),
        ledger.LedgerEntryLine(
          account: "target_account",
          amount: money.Money(
            amount: bigi.from_int(-123),
            decimal_pos: 2,
            currency: "EUR",
          ),
          comment: "comment2",
        ),
      ],
    )

  let res = ledger.to_string(entry)

  should.equal(
    "; comment\n2025/02/01 payee\n  ; comment1\n  source_account  1.23 EUR\n  ; comment2\n  target_account  -1.23 EUR",
    res,
  )
}

pub fn decode_extra_entry_with_decimals_test() {
  let assert Ok([entry]) =
    yaml.parse_string(
      "
date: 01.01.2024
payee: Opening balance
source_account: assets:checking
target_account: equity:opening
amount: 100.50 EUR
",
      ledger.decoder(),
    )
  let assert [source, target] = entry.lines
  should.equal(source.amount, money.Money(bigi.from_int(10_050), 2, "EUR"))
  should.equal(target.amount, money.Money(bigi.from_int(-10_050), 2, "EUR"))
}

pub fn decode_extra_entry_invalid_amount_test() {
  let assert Error(e) =
    yaml.parse_string(
      "
date: 01.01.2024
source_account: assets:checking
target_account: equity:opening
amount: 100,50 EUR
",
      ledger.decoder(),
    )
  should.equal(
    yaml.error_string(e),
    "amount: invalid amount '100,50' in '100,50 EUR', expecting digits with '.' as decimal separator (example: 12.50 EUR)",
  )
}
