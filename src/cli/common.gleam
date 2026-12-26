import cli/config/config
import cli/error.{
  NoExtractorMatch, RuleError, SheetDataError, ToManyExtractorMatched,
  TransactionDataError,
}
import data/extracted_data
import data/ledger
import data/transaction_sheet
import extractor/extractor
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import input_loader/input_file.{type InputFile}
import rule/rule

pub fn find_matching_extractor(
  input_file: InputFile,
  extractors: List(extractor.Extractor),
) -> Result(
  #(extracted_data.ExtractedData, List(extracted_data.ExtractedData)),
  error.ExtractFromFileError,
) {
  let results =
    list.index_map(extractors, fn(e, index) {
      #(extractor.display_name(e, index), e.run(input_file))
    })

  let matches =
    list.filter_map(results, fn(r) {
      case r {
        #(name, Ok(match)) -> Ok(#(name, match))
        #(_, Error(_)) -> Error(Nil)
      }
    })

  case matches {
    [] ->
      Error(
        NoExtractorMatch(
          list.filter_map(results, fn(r) {
            case r {
              #(name, Error(e)) -> Ok(#(name, e))
              #(_, Ok(_)) -> Error(Nil)
            }
          }),
        ),
      )
    [#(_, match)] -> Ok(match)
    matches -> Error(ToManyExtractorMatched(list.map(matches, fn(m) { m.0 })))
  }
}

/// Apply the rules to a transaction (with its number in the document).
pub fn apply_rules(
  transaction: extracted_data.ExtractedData,
  number: Int,
  rules: List(rule.Rule),
) -> Result(extracted_data.ExtractedData, error.ExtractFromFileError) {
  list.try_fold(rules, transaction, fn(trans, rule) {
    case rule.try_apply(trans, rule) {
      Ok(None) -> Ok(trans)
      Ok(Some(trans)) -> Ok(trans)
      Error(e) ->
        Error(RuleError(rule:, transaction: number, data: trans, err: e))
    }
  })
}

pub fn extract_from_file(input_file: InputFile, config: config.Config) {
  use #(sheet, transactions) <- result.try(find_matching_extractor(
    input_file,
    config.extractors,
  ))

  use sheet <- result.try(
    transaction_sheet.from_extracted_data(sheet)
    |> result.map_error(SheetDataError(data: sheet, err: _)),
  )

  use transactions <- result.try(
    transactions
    |> list.index_map(fn(trans, index) { #(index + 1, trans) })
    |> list.try_map(fn(t) {
      let #(number, trans) = t
      use trans <- result.try(apply_rules(trans, number, config.rules))
      ledger.from_extracted_data(trans)
      |> result.map_error(TransactionDataError(
        transaction: number,
        data: trans,
        err: _,
      ))
    }),
  )

  Ok(#(sheet, transactions))
}
