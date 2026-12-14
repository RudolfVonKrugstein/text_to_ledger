//// The `test-extractor` subcommand.
////
//// Runs all extractors on all input files and prints, per file, which
//// extractor matched (and why the others did not), the extracted sheet
//// values and every transaction with its raw text, its values and the
//// applied `transaction` rules. The global rules are not applied.
////
//// This is meant for developing an extractor configuration: the output
//// shows directly how the document is split into transactions and what
//// the `transaction` rules make of them.

import cli/config/config
import cli/error
import colored
import data/extracted_data.{type ExtractedData}
import extractor/extractor.{type Extractor}
import gleam/dict
import gleam/int
import gleam/io
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import input_loader/input_file.{type InputFile}
import input_loader/input_loader
import rule/rule

/// Which files and extractors to test.
pub type Filter {
  Filter(
    /// Only files whose name or title contains this string.
    file: Option(String),
    /// Only the extractor with this name.
    extractor: Option(String),
  )
}

/// The result of testing one file.
pub type Outcome {
  /// Exactly one extractor matched.
  Matched(extractor: String, transactions: Int)
  /// No extractor matched.
  NoMatch
  /// More than one extractor matched (`run` would fail).
  Ambiguous(extractors: List(String))
}

type Summary {
  Summary(
    matched: Int,
    no_match: Int,
    ambiguous: Int,
    transactions: Int,
    failed_files: List(String),
  )
}

pub fn run(
  input_loaders: List(input_loader.InputLoader),
  config: config.Config,
  filter: Filter,
) -> Result(Nil, error.Error) {
  let extractors = select_extractors(config.extractors, filter.extractor)

  use _ <- result.try(case extractors, filter.extractor {
    [], Some(name) -> {
      let names =
        list.index_map(config.extractors, fn(e, i) { display_name(e, i) })
      Error(error.ParseParameterError(
        "no extractor named '"
        <> name
        <> "', available: "
        <> string.join(names, ", "),
      ))
    }
    _, _ -> Ok(Nil)
  })

  use summary <- result.try(
    list.try_fold(input_loaders, Summary(0, 0, 0, 0, []), fn(summary, loader) {
      input_loader.try_fold_load_all(loader, summary, fn(summary, file) {
        case matches_file_filter(file, filter.file) {
          False -> Ok(summary)
          True -> {
            let #(report, outcome) = report_file(file, extractors)
            io.println(report)
            Ok(add_to_summary(summary, file, outcome))
          }
        }
      })
      |> result.map_error(fn(e) {
        case e {
          input_loader.LoaderError(e) -> error.InputLoaderError(e)
          // the folding function never fails
          input_loader.FuncError(_, Nil) ->
            error.ParseParameterError("unreachable")
        }
      })
    }),
  )

  io.println(summary_string(summary))
  Ok(Nil)
}

/// The extractors with their display names, filtered by name.
fn select_extractors(
  extractors: List(Extractor),
  name: Option(String),
) -> List(#(String, Extractor)) {
  extractors
  |> list.index_map(fn(e, i) { #(display_name(e, i), e) })
  |> list.filter(fn(e) {
    case name {
      None -> True
      Some(name) -> e.0 == name
    }
  })
}

fn display_name(e: Extractor, index: Int) -> String {
  case e.name {
    Some(name) -> name
    None -> "#" <> int.to_string(index + 1) <> " (unnamed)"
  }
}

fn matches_file_filter(file: InputFile, filter: Option(String)) -> Bool {
  case filter {
    None -> True
    Some(f) -> string.contains(file.name, f) || string.contains(file.title, f)
  }
}

fn add_to_summary(summary: Summary, file: InputFile, outcome: Outcome) {
  case outcome {
    Matched(transactions:, ..) ->
      Summary(
        ..summary,
        matched: summary.matched + 1,
        transactions: summary.transactions + transactions,
      )
    NoMatch ->
      Summary(..summary, no_match: summary.no_match + 1, failed_files: [
        file.name,
        ..summary.failed_files
      ])
    Ambiguous(_) ->
      Summary(..summary, ambiguous: summary.ambiguous + 1, failed_files: [
        file.name,
        ..summary.failed_files
      ])
  }
}

fn summary_string(s: Summary) -> String {
  let failed = case s.failed_files {
    [] -> ""
    files ->
      "\n"
      <> colored.red("files that would fail:")
      <> "\n"
      <> list.reverse(files)
      |> list.map(fn(f) { "  " <> f })
      |> string.join("\n")
  }

  colored.blue("summary")
  <> "\n  files matched:    "
  <> int.to_string(s.matched)
  <> "\n  no extractor:     "
  <> int.to_string(s.no_match)
  <> "\n  several matched:  "
  <> int.to_string(s.ambiguous)
  <> "\n  transactions:     "
  <> int.to_string(s.transactions)
  <> failed
}

/// Run the extractors on a file and create the report for it.
pub fn report_file(
  file: InputFile,
  extractors: List(#(String, Extractor)),
) -> #(String, Outcome) {
  let results =
    list.map(extractors, fn(e) {
      let #(name, extractor) = e
      #(name, extractor.run(file))
    })

  let header = case file.title == file.name {
    True -> colored.cyan("━━ " <> file.name)
    False -> colored.cyan("━━ " <> file.name <> "  (" <> file.title <> ")")
  }

  let extractor_reports =
    list.map(results, fn(r) {
      let #(name, result) = r
      case result {
        Ok(#(sheet, transactions)) -> matched_report(name, sheet, transactions)
        Error(e) -> failed_report(name, e)
      }
    })

  let matched =
    list.filter_map(results, fn(r) {
      case r {
        #(name, Ok(#(_, transactions))) ->
          Ok(#(name, list.length(transactions)))
        #(_, Error(_)) -> Error(Nil)
      }
    })

  let #(verdict, outcome) = case matched {
    [] -> #(colored.red("→ no extractor matched"), NoMatch)
    [#(name, transactions)] -> #(
      colored.green("→ ok, matched by " <> name),
      Matched(extractor: name, transactions:),
    )
    several -> {
      let names = list.map(several, fn(m) { m.0 })
      #(
        colored.yellow(
          "→ several extractors matched, `run` needs exactly one: "
          <> string.join(names, ", "),
        ),
        Ambiguous(names),
      )
    }
  }

  #(
    string.join([header, ..list.append(extractor_reports, [verdict, ""])], "\n"),
    outcome,
  )
}

fn matched_report(
  name: String,
  sheet: ExtractedData,
  transactions: List(ExtractedData),
) -> String {
  let count = list.length(transactions)
  let title =
    colored.green("  ✓ " <> name)
    <> ": "
    <> int.to_string(count)
    <> " transaction"
    <> case count {
      1 -> ""
      _ -> "s"
    }

  let sheet_lines = [
    "    sheet:",
    ..values_lines(sheet.values, dict.new(), "      ")
  ]

  let transaction_lines =
    list.index_map(transactions, fn(t, i) {
      transaction_lines(
        "transaction " <> int.to_string(i + 1) <> "/" <> int.to_string(count),
        t,
        sheet.values,
      )
    })
    |> list.flatten

  string.join([title, ..list.append(sheet_lines, transaction_lines)], "\n")
}

fn failed_report(name: String, e: extractor.ExtractRunError) -> String {
  let title = colored.red("  ✗ " <> name) <> ": " <> error_summary(e)
  case e {
    // the transaction rules failed on a transaction: show it
    extractor.TransactionInvalid(data:, error: _)
    | extractor.TransactionRuleFailure(data:, error: _) ->
      string.join(
        [title, ..transaction_lines("failing transaction", data, dict.new())],
        "\n",
      )
    _ -> title
  }
}

/// A short description of why an extractor did not match.
/// The (potentially very long) document a regex did not match on is cut.
fn error_summary(e: extractor.ExtractRunError) -> String {
  case e {
    extractor.RuleFailure(data: _, error: rule.RegexMatchError(string:, regex:)) ->
      "regex did not match: " <> regex <> "\n      on: " <> shorten(string, 120)
    e -> extractor.run_error_string(e)
  }
}

fn shorten(s: String, max: Int) -> String {
  let s = string.replace(s, "\n", "⏎")
  case string.length(s) > max {
    True -> string.slice(s, 0, max) <> "…"
    False -> s
  }
}

fn transaction_lines(
  title: String,
  t: ExtractedData,
  sheet_values: dict.Dict(String, String),
) -> List(String) {
  let rules = case t.applied_rules {
    [] -> "  (no rule applied)"
    rules -> "  (rules: " <> string.join(list.reverse(rules), ", ") <> ")"
  }

  let content =
    t.input.content
    |> trim_blank_lines
    |> string.split("\n")
    |> list.map(fn(l) { "      │ " <> l })

  let values = case values_lines(t.values, sheet_values, "      ") {
    [] -> ["      (no values besides the sheet values)"]
    values -> values
  }

  ["    " <> title <> rules, ..list.append(content, values)]
}

/// Format values sorted by key, leaving out the ones equal in `skip`.
fn values_lines(
  values: dict.Dict(String, String),
  skip: dict.Dict(String, String),
  indent: String,
) -> List(String) {
  values
  |> dict.to_list
  |> list.filter(fn(kv) { dict.get(skip, kv.0) != Ok(kv.1) })
  |> list.sort(fn(a, b) { string.compare(a.0, b.0) })
  |> list.map(fn(kv) {
    indent
    <> colored.yellow(kv.0)
    <> ": "
    <> string.replace(kv.1, "\n", "\n" <> indent <> "  ")
  })
}

fn trim_blank_lines(s: String) -> String {
  s
  |> string.split("\n")
  |> list.drop_while(fn(l) { string.trim(l) == "" })
  |> list.reverse
  |> list.drop_while(fn(l) { string.trim(l) == "" })
  |> list.reverse
  |> string.join("\n")
}
