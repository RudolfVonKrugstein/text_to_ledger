//// Modifiers for amounts of money.
////
//// - `amount(<format>)` normalizes a localized number (i.E. `1.234,56`)
////   to the canonical format `1234.56`.
//// - `sign(<var>, <positive>, <negative>)` sets the sign of an amount,
////   based on the value of another variable (i.E. `H`/`S` or `CR`/`DR`).

import gleam/dict
import gleam/list
import gleam/result
import gleam/string
import template/modifier.{
  type ModifierError, type Vars, ApplyError, Modifier, ParameterError,
}

pub fn amount_modifier() {
  Modifier(
    name: "amount",
    aliases: [],
    description: "amount(<format>) or amount(<decimal>, <thousands>): "
      <> "normalize a number to the format 1234.56. "
      <> "Formats: de (1.234,56), en (1,234.56), ch (1'234.56), fr (1 234,56). "
      <> "A leading or trailing + or - is kept as leading sign.",
    apply: fn(values, parameters, _vars) {
      use #(decimal, thousands) <- result.try(amount_format(parameters))
      list.try_map(values, normalize_amount(_, decimal, thousands))
    },
  )
}

pub fn sign_modifier() {
  Modifier(
    name: "sign",
    aliases: [],
    description: "sign(<variable>, <positive>, <negative>): "
      <> "negate the amount if <variable> is <negative>, keep it if it is <positive>. "
      <> "Example: {a|amount(de)|sign(as,H,S)}",
    apply: apply_sign,
  )
}

/// Find the decimal and thousands seperator for the parameters.
fn amount_format(
  parameters: List(String),
) -> Result(#(String, String), ModifierError) {
  case parameters {
    ["de"] -> Ok(#(",", "."))
    ["en"] -> Ok(#(".", ","))
    ["ch"] -> Ok(#(".", "'"))
    ["fr"] -> Ok(#(",", " "))
    [decimal, thousands] if decimal != thousands && decimal != "" ->
      Ok(#(decimal, thousands))
    [format] -> Error(ParameterError("unknown amount format: " <> format))
    _ ->
      Error(ParameterError(
        "expecting a format (de, en, ch, fr) or a decimal and thousands seperator",
      ))
  }
}

/// Is the string non empty and consists only of digits?
fn is_digits(s: String) {
  s != ""
  && string.to_graphemes(s)
  |> list.all(fn(c) { string.contains("0123456789", c) })
}

/// Check that the thousands groups are valid (1-3 digits, then groups of 3).
fn valid_groups(groups: List(String)) {
  case groups {
    [single] -> is_digits(single)
    [first, ..rest] ->
      is_digits(first)
      && string.length(first) <= 3
      && list.all(rest, fn(g) { is_digits(g) && string.length(g) == 3 })
    [] -> False
  }
}

/// Remove a leading or trailing sign, returning if it was negative.
fn split_sign(s: String) -> #(Bool, String) {
  case s {
    "-" <> rest -> #(True, string.trim(rest))
    "+" <> rest -> #(False, string.trim(rest))
    _ ->
      case string.ends_with(s, "-"), string.ends_with(s, "+") {
        True, _ -> #(True, string.trim(string.drop_end(s, 1)))
        _, True -> #(False, string.trim(string.drop_end(s, 1)))
        _, _ -> #(False, s)
      }
  }
}

fn invalid_amount(value: String) -> Result(a, ModifierError) {
  Error(ApplyError("invalid amount: \"" <> value <> "\""))
}

/// Normalize an amount to the format `[-]1234[.56]`.
pub fn normalize_amount(
  value: String,
  decimal: String,
  thousands: String,
) -> Result(String, ModifierError) {
  let #(negative, amount) = split_sign(string.trim(value))

  // A space as thousands seperator can also be a non breaking space.
  let amount = case thousands {
    " " ->
      amount
      |> string.replace("\u{00A0}", " ")
      |> string.replace("\u{202F}", " ")
    _ -> amount
  }

  use #(integer, fraction) <- result.try(case string.split(amount, decimal) {
    [integer] -> Ok(#(integer, ""))
    [integer, fraction] if fraction != "" -> Ok(#(integer, fraction))
    _ -> invalid_amount(value)
  })

  let groups = case thousands {
    "" -> [integer]
    _ -> string.split(integer, thousands)
  }

  case valid_groups(groups), fraction == "" || is_digits(fraction) {
    True, True -> {
      let sign = case negative {
        True -> "-"
        False -> ""
      }
      let fraction = case fraction {
        "" -> ""
        f -> "." <> f
      }
      Ok(sign <> string.concat(groups) <> fraction)
    }
    _, _ -> invalid_amount(value)
  }
}

/// Negate an amount, given as string.
pub fn negate(amount: String) {
  case amount {
    "-" <> rest -> rest
    "+" <> rest -> "-" <> rest
    _ -> "-" <> amount
  }
}

fn apply_sign(
  values: List(String),
  parameters: List(String),
  vars: Vars,
) -> Result(List(String), ModifierError) {
  case parameters {
    [var, positive, negative] -> {
      use indicator <- result.try(
        dict.get(vars, var)
        |> result.try(list.first)
        |> result.map(string.trim)
        |> result.replace_error(ApplyError(
          "variable " <> var <> " for sign not found",
        )),
      )
      case indicator {
        i if i == positive -> Ok(values)
        i if i == negative -> Ok(list.map(values, negate))
        i ->
          Error(ApplyError(
            "sign indicator \""
            <> i
            <> "\" is neither \""
            <> positive
            <> "\" nor \""
            <> negative
            <> "\"",
          ))
      }
    }
    _ ->
      Error(ParameterError(
        "expecting 3 parameters: variable, positive and negative indicator",
      ))
  }
}
