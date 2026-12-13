//// A template to create text (a `String`) using values extracted using
//// named capture groups in regexes.
////
//// Rendering a template allows inserting variables into a string.
//// Variable placeholders are defined using `{` and `}`:
////
//// ```gleam
//// import template/parser/parser
//// import template
//// import io
////
//// fn main() {
////   let template = parser.run("var: {var}")
////   let vars = dict.from_list([#("var", ["value"])])
////   let assert Ok(rendered) = template.render(template, vars)
////   
////   io.println(rendered)
////   // var: value
//// }
//// ```
////
//// The variables can be modified using modificators. This are
//// added behind a variable name using the pipe operator (`|`)
//// and have a name, and optional parameters in paranthese.
//// For examle the `replace` (or short `r`) modfier, replacing
//// a string with another:
////
//// ```gleam
//// import template/parser/parser
//// import template
//// import io
////
//// fn main() {
////   let template = parser.run("var: {var | r(v,V)}")
////   let vars = dict.from_list([#("var", ["value"])])
////   let assert Ok(rendered) = template.render(template, vars)
////   
////   io.println(rendered)
////   // var: Value
//// }
//// ```
////
//// Note, that the variables `vars` values are always lists of strings.
//// That is because they come from named capture groups, which can have
//// several matches when the regex is applied.
//// If you just use a variable, like in the first example above, the
//// value from the first match is used. But there are modifcators, that
//// use all values from the matches. For example the `cancat`, or short
//// `c` modifier:
////
//// ```gleam
//// import template/parser/parser
//// import template
//// import io
////
//// fn main() {
////   let template = parser.run("var: {var | c(-)}")
////   let vars = dict.from_list([#("var", ["1","2","3"])])
////   let assert Ok(rendered) = template.render(template, vars)
////   
////   io.println(rendered)
////   // var: 1-2-3
//// }
//// ```
////
//// All available modifiers (including `amount`, `sign` and `date` for
//// parsing localized amounts and dates) are registered in
//// `template/modifiers/builtin`.

import gleam/dict
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/string
import template/modifier
import template/modifiers/builtin

/// Type for a template.
/// It saves the original string the template has been created form as
/// well as the parsed list of templated parts.
pub type Template {
  Template(input: String, parts: List(TemplatePart))
}

/// Parts of a template.
pub type TemplatePart {
  /// A string, which is added to the output as is.
  Literal(String)

  /// A variable filled by a capture group from a regex with optionaly modifications applied to it.
  Variable(name: String, mods: List(TemplateMod))
}

/// Modifcations, applied to variables inside a template.
pub type TemplateMod {
  Mod(
    /// The name of the modification.
    name: String,
    /// Parameters of the modifications.
    parameters: List(String),
  )
}

/// Type for variables inserted when rendering templates.
/// Since the Vars come from named capture groups in a regex
/// and a regex can have several matxhes, the values are
/// represented as a list, where every entry is from a match.
pub type Vars =
  dict.Dict(String, List(String))

pub type RenderError {
  ModParameterError(mod: String, parameters: List(String), msg: String)
  ModApplyError(mod: String, msg: String)
  UnkownModError(mod: String)
  VariableNotFound(var: String)
}

pub fn error_string(e: RenderError) {
  case e {
    ModApplyError(mod:, msg:) -> "could not apply mod " <> mod <> ": " <> msg
    ModParameterError(mod:, parameters:, msg:) ->
      "invalid parameters for mod "
      <> mod
      <> " ("
      <> string.join(parameters, ", ")
      <> "): "
      <> msg
    UnkownModError(mod:) -> "mod " <> mod <> " is not known"
    VariableNotFound(var:) -> "variable " <> var <> " not found"
  }
}

/// New, empty vars
pub fn empty_vars() {
  dict.new()
}

/// Add a variable value
pub fn add_to_vars(vars: Vars, key: String, value: String) {
  dict.upsert(vars, key, fn(values) {
    case values {
      None -> [value]
      Some(values) -> list.append(values, [value])
    }
  })
}

/// Find an input variable from a list.
fn find_var(name: String, vars: Vars) {
  dict.get(vars, name) |> option.from_result
}

/// Apply a mod to a variable, using the built-in modifiers.
fn apply_mod(
  values: List(String),
  mod: String,
  parameters: List(String),
  vars: Vars,
) -> Result(List(String), RenderError) {
  case dict.get(builtin.registry(), mod) {
    Error(_) -> Error(UnkownModError(mod))
    Ok(modifier) ->
      modifier.apply(values, parameters, vars)
      |> result.map_error(fn(e) {
        case e {
          modifier.ParameterError(msg:) ->
            ModParameterError(mod:, parameters:, msg:)
          modifier.ApplyError(msg:) -> ModApplyError(mod:, msg:)
        }
      })
  }
}

/// Apply list of mods to a variable
fn apply_mods(
  values: List(String),
  mods: List(TemplateMod),
  vars: Vars,
) -> Result(List(String), RenderError) {
  case mods {
    [] -> Ok(values)
    [Mod(name, parameters), ..mods] -> {
      use values <- result.try(apply_mod(values, name, parameters, vars))
      apply_mods(values, mods, vars)
    }
  }
}

/// Render a variable into a string.
fn render_variable(
  name: String,
  mods: List(TemplateMod),
  vars: Vars,
) -> Result(String, RenderError) {
  let values = find_var(name, vars) |> option.unwrap([])

  use values <- result.try(apply_mods(values, mods, vars))

  use value <- result.try(
    list.first(values)
    |> result.map_error(fn(_) { VariableNotFound(var: name) }),
  )

  Ok(value)
}

/// Render the template into a string using variables from regex capture groups.
pub fn render(temp: Template, vars: Vars) -> Result(String, RenderError) {
  use parts <- result.try(
    result.all(
      list.map(temp.parts, fn(part) {
        case part {
          Literal(t) -> Ok(t)
          Variable(name, mods) -> render_variable(name, mods, vars)
        }
      }),
    ),
  )

  Ok(string.concat(parts))
}
