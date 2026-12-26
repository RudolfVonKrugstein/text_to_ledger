import cli/log
import data/extracted_data
import description.{type Description}
import extractor/extractor
import gleam/io
import gleam/list
import gleam/string
import input_loader/error as input_error
import input_loader/input_file
import rule/rule
import simplifile
import yaml/yaml

pub type ExtractFromFileError {
  /// No extractor matched, with the error of every extractor (by name).
  NoExtractorMatch(errors: List(#(String, extractor.ExtractRunError)))
  /// Several extractors matched (their names).
  ToManyExtractorMatched(extractors: List(String))
  /// The sheet data is incomplete or can not be parsed.
  SheetDataError(
    data: extracted_data.ExtractedData,
    err: extracted_data.ExtractedDataError,
  )
  /// A transaction is incomplete or can not be parsed (i.E. into a ledger entry).
  TransactionDataError(
    /// The number of the transaction in the document, starting at 1.
    transaction: Int,
    data: extracted_data.ExtractedData,
    err: extracted_data.ExtractedDataError,
  )
  /// A rule failed on a transaction.
  RuleError(
    rule: rule.Rule,
    /// The number of the transaction in the document, starting at 1.
    transaction: Int,
    data: extracted_data.ExtractedData,
    err: rule.RuleError,
  )
}

pub type Error {
  ParseParameterError(msg: String)
  YamlParseError(file: String, error: yaml.YamlDecodeError)
  InputLoaderError(err: input_error.InputLoaderError)
  ExtractFromFileError(file: input_file.InputFile, err: ExtractFromFileError)
  LoadExtraRulesError(file: String, message: String)
  SaveExtraRulesError(file: String, error: simplifile.FileError)
  EditorError(message: String)
  WriteLedgerError(err: simplifile.FileError)
}

/// Print the error.
pub fn log(e: Error) -> Nil {
  let d = describe(e)
  log.error(d.message, [])
  description.format_details(d.details, "  ") |> list.each(io.println)
}

/// Describe the error.
pub fn describe(e: Error) -> Description {
  case e {
    ParseParameterError(msg:) ->
      description.new("invalid parameters")
      |> description.with("reason", msg)
    YamlParseError(file:, error:) ->
      description.new("unable to load config file")
      |> description.with("file", file)
      |> description.with("error", yaml.error_string(error))
    InputLoaderError(err:) -> input_error.describe(err)
    ExtractFromFileError(file:, err:) ->
      describe_extract_from_file_error(err)
      |> description.within(file_context(file))
    LoadExtraRulesError(file:, message:) ->
      description.new("unable to load extra rules file")
      |> description.with("file", file)
      |> description.with("error", message)
    SaveExtraRulesError(file:, error:) ->
      description.new("unable to save extra rules file")
      |> description.with("file", file)
      |> description.with("reason", simplifile.describe_error(error))
    EditorError(message:) ->
      description.new("unable to launch editor")
      |> description.with("reason", message)
    WriteLedgerError(err:) ->
      description.new("unable to write the ledger file")
      |> description.with("reason", simplifile.describe_error(err))
  }
}

fn file_context(file: input_file.InputFile) -> List(#(String, String)) {
  let title = case file.title == file.name {
    True -> []
    False -> [#("title", file.title)]
  }
  [#("file", file.name), ..list.append(title, [#("loader", file.loader)])]
}

/// Describe an error while extracting a file (without the file itself).
pub fn describe_extract_from_file_error(
  e: ExtractFromFileError,
) -> Description {
  case e {
    NoExtractorMatch(errors:) ->
      description.new("no extractor matched the file")
      |> description.with_all(
        list.map(errors, fn(e) {
          let #(name, error) = e
          #(
            "extractor " <> name,
            description.to_string(describe_run_error(error)),
          )
        }),
      )
    ToManyExtractorMatched(extractors:) ->
      description.new("several extractors matched the file, only one may")
      |> description.with("extractors", string.join(extractors, ", "))
    SheetDataError(data:, err:) ->
      prefix(extracted_data.describe(err), "invalid sheet data: ")
      |> description.with_all(extracted_data.describe_data(data))
    TransactionDataError(transaction:, data:, err:) ->
      prefix(extracted_data.describe(err), "invalid transaction: ")
      |> description.within([extractor.transaction_context(transaction, data)])
      |> description.with_all(extracted_data.describe_data(data))
    RuleError(rule:, transaction:, data:, err:) ->
      prefix(rule.describe(err), "rule failed: ")
      |> description.within([
        extractor.transaction_context(transaction, data),
        #("rule", rule.display_name(rule.name)),
      ])
      |> description.with_all(extracted_data.describe_data(data))
  }
}

/// Describe an extractor's error, with the transaction data, if the error
/// happened in a transaction.
fn describe_run_error(e: extractor.ExtractRunError) -> Description {
  let d = extractor.describe(e)
  case e {
    extractor.TransactionRuleFailure(data:, ..)
    | extractor.TransactionInvalid(data:, ..) ->
      description.with_all(d, extracted_data.describe_data(data))
    extractor.ExtractorFailure(_) | extractor.SheetRuleFailure(..) -> d
  }
}

fn prefix(d: Description, prefix: String) -> Description {
  description.Description(..d, message: prefix <> d.message)
}
