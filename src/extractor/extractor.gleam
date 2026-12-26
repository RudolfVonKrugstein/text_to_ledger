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
import description.{type Description}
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

/// The extractor's name for messages, `index` is its position in the config.
pub fn display_name(extractor: Extractor, index: Int) -> String {
  case extractor.name {
    Some(name) -> name
    None -> "#" <> int.to_string(index + 1) <> " (unnamed)"
  }
}

/// Errors specific to an extractor's own work (parsing CSV, etc.).
pub type ExtractorError {
  CsvError(gsv.Error)
  CsvFileInvalid
  CsvColumnNotFound(column: csv_column.CsvColumn)
}

/// All the ways an `Extractor.run` call can fail.
///
/// Besides its own work, an extractor runs the sheet rule and the
/// `transaction` rules, so these failures are kept as separate arms,
/// together with the rule and the transaction they happened in.
pub type ExtractRunError {
  ExtractorFailure(extractor: ExtractorError)
  /// The sheet rule failed (i.E. its regex did not match the document).
  SheetRuleFailure(
    rule: Option(String),
    data: extracted_data.ExtractedData,
    error: rule.RuleError,
  )
  /// A `transaction` rule failed on a transaction (other than by not matching).
  TransactionRuleFailure(
    rule: Option(String),
    /// The number of the transaction in the document, starting at 1.
    transaction: Int,
    data: extracted_data.ExtractedData,
    error: rule.RuleError,
  )
  /// A transaction is missing `date` or `amount`, or they can not be parsed,
  /// after the extractor's `transaction` rules have been applied.
  TransactionInvalid(
    /// The number of the transaction in the document, starting at 1.
    transaction: Int,
    data: extracted_data.ExtractedData,
    error: extracted_data.ExtractedDataError,
  )
}

/// Describe an extractor error.
pub fn describe_extractor_error(e: ExtractorError) -> Description {
  case e {
    CsvError(gsv.MissingClosingQuote(starting_line:)) ->
      description.new("missing closing quote in csv")
      |> description.with("line", int.to_string(starting_line))
    CsvError(gsv.UnescapedQuote(line:)) ->
      description.new("unescaped quote in csv")
      |> description.with("line", int.to_string(line))
    CsvFileInvalid -> description.new("csv file invalid")
    CsvColumnNotFound(column: csv_column.ByIndex(i)) ->
      description.new(
        "csv column with index " <> int.to_string(i) <> " not found",
      )
    CsvColumnNotFound(column: csv_column.ByName(n)) ->
      description.new("csv column '" <> n <> "' not found")
  }
}

/// Describe a run error, including the rule and the transaction it
/// happened in. The data itself is not included (see
/// `extracted_data.describe_data` and `error_data`).
pub fn describe(e: ExtractRunError) -> Description {
  case e {
    ExtractorFailure(extractor:) -> describe_extractor_error(extractor)
    SheetRuleFailure(rule: name, data: _, error:) ->
      rule.describe(error)
      |> description.within([#("sheet rule", rule.display_name(name))])
    TransactionRuleFailure(rule: name, transaction:, data:, error:) ->
      rule.describe(error)
      |> description.within([
        transaction_context(transaction, data),
        #("transaction rule", rule.display_name(name)),
      ])
    TransactionInvalid(transaction:, data:, error:) -> {
      let d = extracted_data.describe(error)
      description.Description(
        ..d,
        message: "invalid transaction: " <> d.message,
      )
      |> description.within([transaction_context(transaction, data)])
    }
  }
}

/// The data the error happened on, if any.
pub fn error_data(e: ExtractRunError) -> Option(extracted_data.ExtractedData) {
  case e {
    ExtractorFailure(_) -> None
    SheetRuleFailure(data:, ..) -> Some(data)
    TransactionRuleFailure(data:, ..) -> Some(data)
    TransactionInvalid(data:, ..) -> Some(data)
  }
}

/// Identify a transaction by its number and the start of its text.
pub fn transaction_context(
  transaction: Int,
  data: extracted_data.ExtractedData,
) -> #(String, String) {
  #(
    "transaction",
    "#"
      <> int.to_string(transaction)
      <> ": "
      <> description.excerpt(data.input.content),
  )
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
      transactions
      |> list.index_map(fn(transaction, index) { #(index + 1, transaction) })
      |> list.try_map(fn(t) {
        let #(number, transaction) = t
        use transaction <- result.try(
          list.try_fold(rules, transaction, fn(data, rule) {
            case rule.try_apply(data, rule) {
              Ok(None) -> Ok(data)
              Ok(Some(data)) -> Ok(data)
              Error(error) ->
                Error(TransactionRuleFailure(
                  rule: rule.name,
                  transaction: number,
                  data:,
                  error:,
                ))
            }
          }),
        )
        validate_transaction(number, transaction)
      })
  }
}

fn validate_transaction(
  number: Int,
  data: extracted_data.ExtractedData,
) -> Result(extracted_data.ExtractedData, ExtractRunError) {
  let check = fn(r: Result(a, extracted_data.ExtractedDataError)) {
    result.map_error(r, fn(error) {
      TransactionInvalid(transaction: number, data:, error:)
    })
  }
  use _ <- result.try(check(extracted_data.get_trans_date(data, "date")))
  use _ <- result.try(check(extracted_data.get_money(data, "amount")))
  Ok(data)
}
