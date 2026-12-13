//// Modifier for dates.
////
//// `date(<pattern>)` parses a date in the given pattern and converts it
//// to the canonical format used internally (`dd.mm.yyyy`).
////
//// The pattern consists of the fields `d`/`dd` (day), `m`/`mm` (month)
//// and `yy`/`yyyy` (year). Every other character has to match literally.
//// Fields may be missing, resulting in partial dates:
////
//// | pattern      | input        | output       |
//// |--------------|--------------|--------------|
//// | `yyyy-mm-dd` | `2025-03-05` | `05.03.2025` |
//// | `m/d/yyyy`   | `3/5/2025`   | `05.03.2025` |
//// | `dd.mm.yy`   | `05.03.25`   | `05.03.2025` |
//// | `dd.mm.`     | `05.03.`     | `05.03.`     |
//// | `mm/yyyy`    | `03/2025`    | `03.2025`    |

import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/regexp
import gleam/result
import gleam/string
import template/modifier.{
  type ModifierError, ApplyError, Modifier, ParameterError,
}

pub fn date_modifier() {
  Modifier(
    name: "date",
    aliases: [],
    description: "date(<pattern>): parse a date and convert it to dd.mm.yyyy. "
      <> "The pattern uses d/dd (day), m/mm (month), yy/yyyy (year), "
      <> "other characters must match literally. Example: date(yyyy-mm-dd)",
    apply: fn(values, parameters, _vars) {
      case parameters {
        [pattern] -> {
          use parser <- result.try(compile(pattern))
          list.try_map(values, parse(parser, _))
        }
        _ -> Error(ParameterError("expecting one parameter: the date pattern"))
      }
    },
  )
}

type Field {
  Day
  Month
  ShortYear
  Year
}

/// A compiled date pattern.
pub opaque type DateParser {
  DateParser(pattern: String, regex: regexp.Regexp, fields: List(Field))
}

/// Split the pattern in runs of the same character.
fn runs(chars: List(String), acc: List(String)) -> List(String) {
  case chars, acc {
    [], _ -> list.reverse(acc)
    [c, ..rest], [last, ..acc_rest] ->
      case string.starts_with(last, c) && string.contains("dmy", c) {
        True -> runs(rest, [last <> c, ..acc_rest])
        False -> runs(rest, [c, ..acc])
      }
    [c, ..rest], [] -> runs(rest, [c])
  }
}

/// Escape a literal character for use in a regex.
fn escape(c: String) {
  case string.contains("\\^$.|?*+()[]{}/-", c) {
    True -> "\\" <> c
    False -> c
  }
}

/// Compile a date pattern.
pub fn compile(pattern: String) -> Result(DateParser, ModifierError) {
  let parts =
    runs(string.to_graphemes(pattern), [])
    |> list.map(fn(run) {
      case run {
        "d" -> Ok(#(Some(Day), "([0-9]{1,2})"))
        "dd" -> Ok(#(Some(Day), "([0-9]{2})"))
        "m" -> Ok(#(Some(Month), "([0-9]{1,2})"))
        "mm" -> Ok(#(Some(Month), "([0-9]{2})"))
        "yy" -> Ok(#(Some(ShortYear), "([0-9]{2})"))
        "yyyy" -> Ok(#(Some(Year), "([0-9]{4})"))
        "d" <> _ | "m" <> _ | "y" <> _ ->
          Error(ParameterError(
            "invalid field \"" <> run <> "\" in date pattern " <> pattern,
          ))
        c -> Ok(#(None, escape(c)))
      }
    })
    |> result.all

  use parts <- result.try(parts)
  let fields = list.filter_map(parts, fn(p) { option.to_result(p.0, Nil) })
  let kinds =
    list.map(fields, fn(f) {
      case f {
        ShortYear -> Year
        f -> f
      }
    })

  use <- check(
    fields != [],
    "date pattern " <> pattern <> " contains no day, month or year",
  )
  use <- check(
    list.length(list.unique(kinds)) == list.length(kinds),
    "date pattern " <> pattern <> " contains a field twice",
  )
  use <- check(
    !{ list.contains(kinds, Day) && list.contains(kinds, Year) }
      || list.contains(kinds, Month),
    "date pattern " <> pattern <> " has day and year, but no month",
  )

  let source = "^" <> string.concat(list.map(parts, fn(p) { p.1 })) <> "$"
  use regex <- result.try(
    regexp.from_string(source)
    |> result.replace_error(ParameterError("invalid date pattern " <> pattern)),
  )

  Ok(DateParser(pattern:, regex:, fields:))
}

fn check(condition: Bool, msg: String, next: fn() -> Result(a, ModifierError)) {
  case condition {
    True -> next()
    False -> Error(ParameterError(msg))
  }
}

/// Parse a date and convert it to the canonical format.
pub fn parse(
  parser: DateParser,
  value: String,
) -> Result(String, ModifierError) {
  let error = fn(msg) {
    Error(ApplyError(
      "invalid date \"" <> value <> "\" for pattern " <> parser.pattern <> msg,
    ))
  }

  case regexp.scan(parser.regex, string.trim(value)) {
    [regexp.Match(submatches:, ..)] -> {
      let values =
        list.zip(parser.fields, submatches)
        |> list.filter_map(fn(fv) {
          case fv.1 {
            Some(s) ->
              int.parse(s)
              |> result.map(fn(i) { #(fv.0, i) })
            None -> Error(Nil)
          }
        })

      let get = fn(field) { list.key_find(values, field) |> option.from_result }
      let day = get(Day)
      let month = get(Month)
      let year = case get(ShortYear), get(Year) {
        Some(y), _ -> Some(2000 + y)
        None, y -> y
      }

      case in_range(day, 1, 31), in_range(month, 1, 12) {
        True, True -> Ok(format(day, month, year))
        False, _ -> error(": day out of range")
        _, False -> error(": month out of range")
      }
    }
    _ -> error("")
  }
}

fn in_range(value: Option(Int), min: Int, max: Int) {
  case value {
    None -> True
    Some(v) -> v >= min && v <= max
  }
}

fn pad(i: Int, len: Int) {
  string.pad_start(int.to_string(i), len, "0")
}

/// Format the (partial) date in the canonical format.
fn format(day: Option(Int), month: Option(Int), year: Option(Int)) {
  case day, month, year {
    Some(d), Some(m), Some(y) ->
      pad(d, 2) <> "." <> pad(m, 2) <> "." <> pad(y, 4)
    Some(d), Some(m), None -> pad(d, 2) <> "." <> pad(m, 2) <> "."
    None, Some(m), Some(y) -> pad(m, 2) <> "." <> pad(y, 4)
    Some(d), None, None -> pad(d, 2)
    None, Some(m), None -> pad(m, 2)
    None, None, Some(y) -> pad(y, 4)
    // excluded by the pattern checks in `compile`
    _, _, _ -> ""
  }
}
