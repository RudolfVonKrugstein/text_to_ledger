//// An extractor extracts the initial `ExtractedData` from
//// an `InputFile`. Running an extractor on an `InputFile` can
//// either fail (no match) or return a list of `ExtractedData`
//// for the transactions, as well as one `ExtractedData` for the sheet.
////
//// How the extractor creates this data depends on its type.
////
//// - The `TextExtractor` uses regexes to extract the data
////   from any text document.
//// - The `CsvExtractor` parses a CSV document and creates the
////   transactions from the lines.
////
//// Both then apply their `transaction` rules to every transaction.
//// These parse the format specific raw values (i.E. the transaction
//// text) into the standard values `date`, `amount`, `subject`, ...

import data/extracted_data
import extractor/csv/csv_column
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gsv
import input_loader/input_file
import rule/rule

/// The Extractor, its just the `run` function doing the extraction.
pub type Extractor {
  Extractor(
    name: Option(String),
    run: fn(input_file.InputFile) ->
      Result(
        #(extracted_data.ExtractedData, List(extracted_data.ExtractedData)),
        ExtractRunError,
      ),
  )
}

/// Errors specific to an extractor's own work (parsing CSV, etc.).
pub type ExtractorError {
  CsvError(gsv.Error)
  CsvFileInvalid
  CsvColumnNotFound(column: csv_column.CsvColumn)
}

/// All the ways an `Extractor.run` call can fail.
///
/// An extractor runs a rule internally to populate sheet values,
/// so its failure is either a true extractor problem or a downstream
/// rule problem — kept as separate arms to preserve that origin.
pub type ExtractRunError {
  ExtractorFailure(extractor: ExtractorError)
  RuleFailure(data: extracted_data.ExtractedData, error: rule.RuleError)
  /// A `transaction` rule failed on a transaction (other than by not matching).
  TransactionRuleFailure(
    data: extracted_data.ExtractedData,
    error: rule.RuleError,
  )
  /// A transaction is missing `date` or `amount`, or they can not be parsed,
  /// after the extractor's `transaction` rules have been applied.
  TransactionInvalid(
    data: extracted_data.ExtractedData,
    error: extracted_data.ExtractedDataError,
  )
}

/// A human readable description of an extractor error.
pub fn extractor_error_string(e: ExtractorError) -> String {
  case e {
    CsvError(gsv.MissingClosingQuote(starting_line:)) ->
      "missing closing quote in csv (line "
      <> int.to_string(starting_line)
      <> ")"
    CsvError(gsv.UnescapedQuote(line:)) ->
      "unescaped quote in csv (line " <> int.to_string(line) <> ")"
    CsvFileInvalid -> "csv file invalid"
    CsvColumnNotFound(column: csv_column.ByIndex(i)) ->
      "csv column with index " <> int.to_string(i) <> " not found"
    CsvColumnNotFound(column: csv_column.ByName(n)) ->
      "csv column '" <> n <> "' not found"
  }
}

/// A human readable description of an extractor run error.
pub fn run_error_string(e: ExtractRunError) -> String {
  case e {
    ExtractorFailure(extractor:) -> extractor_error_string(extractor)
    RuleFailure(data: _, error:) -> rule.error_string(error)
    TransactionRuleFailure(data: _, error:) ->
      "transaction rule failed: " <> rule.error_string(error)
    TransactionInvalid(data: _, error:) ->
      "invalid transaction: " <> extracted_data.error_string(error)
  }
}

/// Apply the extractor's `transaction` rules to all transactions.
///
/// Rules which do not match (or miss an input value) are skipped.
/// If there is at least one rule, every transaction must afterwards
/// have a parsable `date` and `amount`.
pub fn apply_transaction_rules(
  transactions: List(extracted_data.ExtractedData),
  rules: List(rule.Rule),
) -> Result(List(extracted_data.ExtractedData), ExtractRunError) {
  case rules {
    [] -> Ok(transactions)
    rules ->
      list.try_map(transactions, fn(transaction) {
        use transaction <- result.try(
          list.try_fold(rules, transaction, fn(data, rule) {
            case rule.try_apply(data, rule) {
              Ok(None) -> Ok(data)
              Ok(Some(data)) -> Ok(data)
              Error(error) -> Error(TransactionRuleFailure(data:, error:))
            }
          }),
        )
        use transaction <- result.try(validate_transaction(transaction))
        Ok(transaction)
      })
  }
}

fn validate_transaction(
  data: extracted_data.ExtractedData,
) -> Result(extracted_data.ExtractedData, ExtractRunError) {
  let check = fn(r: Result(a, extracted_data.ExtractedDataError)) {
    result.map_error(r, fn(error) { TransactionInvalid(data:, error:) })
  }
  use _ <- result.try(check(extracted_data.get_trans_date(data, "date")))
  use _ <- result.try(check(extracted_data.get_money(data, "amount")))
  Ok(data)
}
