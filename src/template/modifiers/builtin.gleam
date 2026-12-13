//// The registry of all built-in template modifiers.
////
//// To add a modifier, implement a `modifier.Modifier` and add it to `all`.

import gleam/dict
import gleam/list
import gleam/string
import template/modifier.{
  type ModifierError, type Vars, ApplyError, Modifier, ParameterError,
}
import template/modifiers/amount
import template/modifiers/date

/// All built-in modifiers.
pub fn all() -> List(modifier.Modifier) {
  [
    default_modifier(),
    same_modifier(),
    replace_modifier(),
    concat_modifier(),
    amount.amount_modifier(),
    amount.sign_modifier(),
    date.date_modifier(),
  ]
}

/// All built-in modifiers by name and alias.
pub fn registry() -> dict.Dict(String, modifier.Modifier) {
  all()
  |> list.flat_map(fn(m) {
    [m.name, ..m.aliases] |> list.map(fn(name) { #(name, m) })
  })
  |> dict.from_list
}

fn default_modifier() {
  Modifier(
    name: "default",
    aliases: ["d"],
    description: "default(<value>): use <value> if the variable has no value",
    apply: apply_default,
  )
}

fn same_modifier() {
  Modifier(
    name: "same",
    aliases: [],
    description: "same: fail unless all captured values are the same, use that value",
    apply: apply_same,
  )
}

fn replace_modifier() {
  Modifier(
    name: "replace",
    aliases: ["r"],
    description: "replace(<orig>, <replacement>) or r(...): replace all occurences of <orig>",
    apply: apply_replace,
  )
}

fn concat_modifier() {
  Modifier(
    name: "concat",
    aliases: ["c"],
    description: "concat(<seperator>) or c(...): join all captured values, using an optional seperator",
    apply: apply_concat,
  )
}

fn apply_default(
  values: List(String),
  parameters: List(String),
  _vars: Vars,
) -> Result(List(String), ModifierError) {
  case parameters, values {
    [default], [] -> Ok([default])
    [_], values -> Ok(values)
    _, _ -> Error(ParameterError("default takes one parameter"))
  }
}

fn apply_same(
  values: List(String),
  parameters: List(String),
  _vars: Vars,
) -> Result(List(String), ModifierError) {
  case parameters {
    [] -> all_same(values)
    _ -> Error(ParameterError("same takes no parameters"))
  }
}

fn all_same(values: List(String)) -> Result(List(String), ModifierError) {
  case values {
    [] -> Ok([])
    [a] -> Ok([a])
    [a, b, ..cs] if a == b -> all_same([b, ..cs])
    [a, b, ..] ->
      Error(ApplyError(
        "same mod applied, but not all captures values are the same ("
        <> a
        <> " != "
        <> b
        <> ")",
      ))
  }
}

fn apply_replace(
  values: List(String),
  parameters: List(String),
  _vars: Vars,
) -> Result(List(String), ModifierError) {
  case parameters {
    [orig, replace] ->
      Ok(list.map(values, fn(v) { string.replace(v, orig, replace) }))
    _ -> Error(ParameterError("replace takes 2 parameters"))
  }
}

fn apply_concat(
  values: List(String),
  parameters: List(String),
  _vars: Vars,
) -> Result(List(String), ModifierError) {
  case parameters {
    [] -> Ok([string.join(values, "")])
    [sep] -> Ok([string.join(values, sep)])
    _ -> Error(ParameterError("concat takes at most 1 parameter"))
  }
}
