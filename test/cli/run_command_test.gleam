import bigi
import cli/run_command
import data/date
import data/ledger
import data/money
import filepath
import gleam/option.{None}
import gleam/string
import gleeunit/should
import simplifile
import temporary

fn entry(payee: String) {
  ledger.new(
    input: None,
    file: None,
    date: date.Date(2024, 2, 1),
    payee:,
    comment: "",
    accounts: #("assets:checking", "expenses:rent"),
    amount: money.Money(bigi.from_int(-50_000), 2, "EUR"),
  )
}

pub fn write_ledger_replaces_output_test() {
  use dir <- temporary.create(temporary.directory())
  let output = filepath.join(dir, "out.ledger")
  let assert Ok(_) = simplifile.write(output, "old content")

  let assert Ok(Nil) =
    run_command.write_ledger(output, [entry("Landlord"), entry("Other")])

  let assert Ok(content) = simplifile.read(output)
  should.be_false(string.contains(content, "old content"))
  should.be_true(string.contains(content, "Landlord"))
  should.be_true(string.contains(content, "Other"))
  // the temporary file has been renamed
  should.equal(simplifile.read_directory(dir), Ok(["out.ledger"]))
}

pub fn write_ledger_error_test() {
  use dir <- temporary.create(temporary.directory())
  let output = filepath.join(dir, "missing/out.ledger")

  should.be_error(run_command.write_ledger(output, [entry("Landlord")]))
}
