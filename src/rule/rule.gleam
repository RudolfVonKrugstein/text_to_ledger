//// A rule adds or updates variables to `ExtractedData`
//// by applying regexes to existing variable or the file content
//// and rendering templates into new variables.

import data/extracted_data.{type ExtractedData, ExtractedData}
import decode_ext
import description.{type Description}
import extractor/extract_regex.{type ExtractRegex}
import gleam/dict
import gleam/dynamic/decode
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import regex/regex
import regexp_ext
import template/parser/parser
import template/template

/// The rule to add information/variables to `ExtractedData`
pub type Rule {
  Rule(
    /// Name of the rule, just for tracing/debuging
    name: Option(String),
    /// The regexes with named capture groups
    regexes: List(ExtractRegex),
    /// The variables/values to render in case of sucessfull match of the regexes
    values: dict.Dict(String, template.Template),
    /// Stop processing after this rule
    final: Bool,
  )
}

/// Decode a rule, that may have children.
///
/// If it does not have children, than a list with just the rule is returned.
/// Otherwise the outer rule is merged with the children and returned as a list.
pub fn with_children_decoder() -> decode.Decoder(List(Rule)) {
  use name <- decode.optional_field(
    "name",
    None,
    decode.optional(decode.string),
  )

  use children <- decode.optional_field(
    "children",
    None,
    decode.optional(decode.list(with_children_decoder())),
  )

  case children {
    None -> {
      use res <- decode.then(decoder())
      decode.success([res])
    }
    Some(children) -> {
      use regexes <- decode.optional_field("regexes", [], regex_list_decoder())
      use values <- decode.optional_field(
        "values",
        dict.new(),
        decode.dict(decode.string, parser.decode_template()),
      )
      use final <- decode.optional_field("final", False, decode.bool)

      decode.success(
        list.map(list.flatten(children), fn(child) {
          Rule(
            name: case name {
              None -> child.name
              Some(name) -> Some(name <> "/" <> child.name |> option.unwrap(""))
            },
            regexes: list.append(regexes, child.regexes),
            values: dict.merge(values, child.values),
            final: final || child.final,
          )
        }),
      )
    }
  }
}

/// Decode a single rule.
///
/// Decode a rule from `Dynamic`
pub fn decoder() -> decode.Decoder(Rule) {
  use name <- decode.optional_field(
    "name",
    None,
    decode.optional(decode.string),
  )
  use regexes <- decode.field("regexes", regex_list_decoder())
  use values <- decode.optional_field(
    "values",
    dict.new(),
    decode.dict(decode.string, parser.decode_template()),
  )
  use final <- decode.optional_field("final", False, decode.bool)

  decode.success(Rule(name:, regexes:, values:, final:))
}

/// Decode a list of rules (each may have children) or a single rule
/// into a flat list of rules.
pub fn list_decoder() -> decode.Decoder(List(Rule)) {
  decode_ext.by_shape(expected: "a rule or a list of rules", zero: [], cases: [
    #(
      decode_ext.ListShape,
      decode.list(with_children_decoder()) |> decode.map(list.flatten),
    ),
    #(decode_ext.MapShape, with_children_decoder()),
  ])
}

/// Decode a single regex or a list into a list
fn regex_list_decoder() -> decode.Decoder(List(ExtractRegex)) {
  let single_regex = regex.regex_opt_decoder() |> decode.map(fn(r) { [r] })

  decode_ext.by_shape(
    expected: "a list of regexes or a mapping from values to regexes",
    zero: [],
    cases: [
      #(decode_ext.ListShape, decode.list(extract_regex.decoder("content"))),
      #(decode_ext.MapShape, regex_dict_decoder(single_regex)),
    ],
  )
}

/// The mapping form of the regexes: `<on>: <regex or list of regexes>`
fn regex_dict_decoder(
  single_regex: decode.Decoder(List(regex.RegexWithOpts)),
) -> decode.Decoder(List(ExtractRegex)) {
  use dict <- decode.then(decode.dict(
    decode.string,
    decode_ext.by_shape(
      expected: "a regex or a list of regexes",
      zero: [],
      cases: [
        #(decode_ext.StringShape, single_regex),
        #(decode_ext.MapShape, single_regex),
        #(decode_ext.ListShape, decode.list(regex.regex_opt_decoder())),
      ],
    ),
  ))

  let regexes =
    dict.to_list(dict)
    |> list.try_map(fn(e) {
      let #(on, regexes) = e
      use on <- result.try(extract_regex.parse_on(on))
      Ok(
        list.map(regexes, fn(regex) { extract_regex.ExtractRegex(regex:, on:) }),
      )
    })

  case regexes {
    Ok(regexes) -> decode.success(list.flatten(regexes))
    Error(msg) -> decode.failure([], msg)
  }
}

/// The errors that can happen through extraction
pub type RuleError {
  /// Regex did not match
  RegexMatchError(string: String, regex: String)
  /// Error during rendering of template
  TemplateRenderError(template: String, error: template.RenderError)
  /// Input variable was not found
  InputValueNotFound(name: String)
  /// Ah key would be overwritten
  KeyOverwriteError(keys: List(String))
}

/// Describe the error. The text a regex did not match is shortened,
/// since it can be a whole document.
pub fn describe(e: RuleError) -> Description {
  case e {
    RegexMatchError(string:, regex:) ->
      description.new("regex did not match")
      |> description.with("regex", regex)
      |> description.with("on", description.shorten(string, 200))
    TemplateRenderError(template:, error:) ->
      description.new("unable to render template")
      |> description.with("template", template)
      |> description.with("reason", template.error_string(error))
    InputValueNotFound(name:) ->
      description.new("value '" <> name <> "' does not exist")
    KeyOverwriteError(keys:) ->
      description.new("rule would overwrite existing values")
      |> description.with("overwritten values", string.join(keys, ", "))
  }
}

/// The rule's name for messages.
pub fn display_name(rule: Option(String)) -> String {
  option.unwrap(rule, "(unnamed)")
}

/// Collect variables by applying regexes and getting all values for named captures groups.
fn collect_variables(
  regexes: List(ExtractRegex),
  data: ExtractedData,
) -> Result(dict.Dict(String, List(String)), RuleError) {
  extend_variables(regexes, data, template.empty_vars())
}

/// Extend variables by applying regexes and getting all values for named captures groups.
fn extend_variables(
  regexes: List(ExtractRegex),
  data: ExtractedData,
  start: template.Vars,
) -> Result(dict.Dict(String, List(String)), RuleError) {
  list.try_fold(regexes, start, fn(vars, regex) {
    use target <- result.try(case regex.on {
      extract_regex.OnVariable("content") -> Ok(data.input.content)
      extract_regex.OnVariable("file.name") -> Ok(data.input.name)
      extract_regex.OnVariable("file.title") -> Ok(data.input.title)
      extract_regex.OnVariable(t) ->
        dict.get(data.values, t)
        |> result.map_error(fn(_) { InputValueNotFound(t) })
      extract_regex.OnTemplate(t) ->
        template.render(t, dict.merge(data_vars(data), vars))
        |> result.map_error(fn(error) {
          case error {
            template.VariableNotFound(var:) -> InputValueNotFound(var)
            error -> TemplateRenderError(template: t.input, error:)
          }
        })
    })
    let captures =
      regexp_ext.capture_names(with: regex.regex.regex, over: target)

    case captures {
      [] if regex.regex.optional == True -> Ok(vars)
      [] -> Error(RegexMatchError(target, regex.regex.original))
      captures ->
        Ok(
          list.fold(list.flatten(captures), vars, fn(vars, capture) {
            let regexp_ext.NamedCapture(name:, value:) = capture

            template.add_to_vars(vars, name, value)
          }),
        )
    }
  })
}

/// The variables available to a template in `on`: all values of the data,
/// the input (`content`, `file.name`, `file.title`) and, taking precedence,
/// everything captured by the previous regexes of the same rule.
fn data_vars(data: ExtractedData) -> template.Vars {
  data.values
  |> dict.map_values(fn(_, value) { [value] })
  |> dict.insert("content", [data.input.content])
  |> dict.insert("file.name", [data.input.name])
  |> dict.insert("file.title", [data.input.title])
}

fn dict_fold_error(
  over dict: dict.Dict(k, v),
  from initial: acc,
  with fun: fn(acc, k, v) -> Result(acc, e),
) -> Result(acc, e) {
  dict.fold(dict, Ok(initial), fn(acc, k, v) {
    case acc {
      Error(_) -> acc
      Ok(acc) -> fun(acc, k, v)
    }
  })
}

fn dict_map_values_error(
  over dict: dict.Dict(k, v),
  with fun: fn(v) -> Result(res, e),
) {
  dict_fold_error(dict, dict.new(), fn(acc, k, v) {
    use v <- result.try(fun(v))
    Ok(dict.insert(acc, k, v))
  })
}

/// Apply a rule to `ExtractedData`.
/// Gives back an error if it can not be applied.
pub fn apply(
  data: ExtractedData,
  rule: Rule,
) -> Result(ExtractedData, RuleError) {
  case data.finalized {
    True -> Ok(data)
    False -> {
      use vars <- result.try(collect_variables(rule.regexes, data))

      use new_values <- result.try(
        rule.values
        |> dict_map_values_error(fn(template) {
          template.render(template, vars)
          |> result.map_error(fn(error) {
            TemplateRenderError(template: template.input, error:)
          })
        }),
      )

      let existing_keys =
        list.fold(dict.keys(new_values), [], fn(acc, key) {
          case dict.has_key(data.values, key) {
            True -> [key, ..acc]
            False -> acc
          }
        })

      use _ <- result.try(case existing_keys {
        [] -> Ok(Nil)
        keys -> Error(KeyOverwriteError(keys))
      })

      Ok(
        ExtractedData(
          ..data,
          values: dict.merge(data.values, new_values),
          finalized: rule.final,
        )
        |> extracted_data.with_option_rule(rule.name),
      )
    }
  }
}

/// Apply a rule to `ExtractedData`, but dont give
/// back an error if the rule cannot be applied
/// becaue a regex does not match or an input variable is not found.
/// Instead give back `None` in these cases.
pub fn try_apply(
  data: ExtractedData,
  rule: Rule,
) -> Result(Option(ExtractedData), RuleError) {
  case apply(data, rule) {
    Error(RegexMatchError(_, _)) -> Ok(None)
    Error(InputValueNotFound(_)) -> Ok(None)
    Error(e) -> Error(e)
    Ok(e) -> Ok(Some(e))
  }
}

/// Try apply (see `try_apply`) but give back the
/// original data instead of None if it cannot be applied.
pub fn try_maybe_apply(
  data: ExtractedData,
  rule: Rule,
) -> Result(ExtractedData, RuleError) {
  try_apply(data, rule) |> result.map(option.unwrap(_, data))
}
