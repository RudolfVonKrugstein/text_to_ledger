import cli/common
import cli/config/config
import cli/error.{ExtractFromFileError, InputLoaderError}
import data/continuation_check
import data/ledger
import data/sanity_check
import data/transaction_sheet
import gleam/float
import gleam/int
import gleam/io
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/string
import input_loader/input_loader
import simplifile

fn clear_line() {
  io.print("\u{001B}[2K\r")
}

fn move_cursor_up(lines: Int) {
  io.print("\u{001B}[" <> int.to_string(lines) <> "A")
}

fn progress_bar(current: Int, total: Int, width: Int) -> String {
  let progress = case total {
    0 -> 0.0
    _ -> int.to_float(current) /. int.to_float(total)
  }
  let filled = float.round(progress *. int.to_float(width))
  let filled_str = string.repeat("█", filled)
  let empty_str = string.repeat("░", width - filled)
  let percentage = float.round(progress *. 100.0)
  "[" <> filled_str <> empty_str <> "] " <> int.to_string(percentage) <> "%"
}

fn extract_with_input_loader(
  loader: input_loader.InputLoader,
  config: config.Config,
) -> Result(
  List(#(transaction_sheet.TransactionSheet, List(ledger.LedgerEntry))),
  error.Error,
) {
  input_loader.try_load_all(loader, fn(in_file) {
    move_cursor_up(1)
    clear_line()
    move_cursor_up(1)
    clear_line()
    io.println(
      int.to_string(in_file.progress + 1)
      <> "/"
      <> case in_file.total_files {
        None -> "?"
        Some(tf) -> int.to_string(tf)
      }
      <> ": "
      <> in_file.name,
    )
    case in_file.total_files {
      None -> io.println("...")
      Some(tf) -> {
        io.println(progress_bar(in_file.progress + 1, tf, 30))
      }
    }

    common.extract_from_file(in_file, config)
  })
  |> result.map_error(fn(te) {
    case te {
      input_loader.LoaderError(e) -> InputLoaderError(e)
      input_loader.FuncError(f, e) -> ExtractFromFileError(f, e)
    }
  })
}

pub fn run(
  input_loaders: List(input_loader.InputLoader),
  config: config.Config,
  output: String,
) -> Result(Nil, error.Error) {
  use extracted <- result.try(
    list.try_map(input_loaders, fn(input_loader) {
      use extracted <- result.try(extract_with_input_loader(
        input_loader,
        config,
      ))

      echo list.map(extracted, fn(e) {
        let #(sheet, ledger) = e
        sanity_check.sanity_checks(sheet, ledger)
      })

      echo continuation_check.check_continuation(
        list.map(extracted, fn(e) {
          let #(sheet, _ledger) = e
          sheet
        }),
      )

      Ok(extracted)
    }),
  )

  let entries =
    extracted
    |> list.flatten
    |> list.flat_map(fn(e) {
      let #(_sheet, ledger) = e
      ledger
    })

  write_ledger(output, list.append(config.extra_entries, entries))
}

/// Write the ledger file.
///
/// Only called once everything has been extracted, so a failed run never
/// leaves an empty or partial output behind. The content is written to a
/// temporary file first, which then replaces `output`.
pub fn write_ledger(
  output: String,
  entries: List(ledger.LedgerEntry),
) -> Result(Nil, error.Error) {
  let content =
    entries
    |> list.map(fn(entry) { ledger.to_string(entry) <> "\n\n" })
    |> string.concat

  let tmp = output <> ".tmp"

  use _ <- result.try(
    simplifile.write(tmp, content) |> result.map_error(error.WriteLedgerError),
  )

  case simplifile.rename(at: tmp, to: output) {
    Ok(Nil) -> Ok(Nil)
    Error(e) -> {
      let _ = simplifile.delete(tmp)
      Error(error.WriteLedgerError(e))
    }
  }
}
