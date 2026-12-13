//// Types for template modifiers ("mods").
////
//// A modifier transforms the values of a variable inside a template,
//// i.E. `{amount|amount(de)}`. Every modifier is described by a
//// `Modifier` value, so that new modifiers can be added by adding
//// them to the registry in `template/modifiers/builtin`.

import gleam/dict

/// The values of all variables available while rendering a template.
/// (Same as `template.Vars`, repeated here to avoid an import cycle.)
pub type Vars =
  dict.Dict(String, List(String))

/// Error returned by a modifier.
pub type ModifierError {
  /// The parameters given to the modifier are invalid.
  ParameterError(msg: String)
  /// The modifier could not be applied to the values.
  ApplyError(msg: String)
}

/// The function applying a modifier.
///
/// It gets the values of the variable it is applied to, the parameters
/// given in the template and all variables (for modifiers that refer to
/// other variables).
pub type ApplyFn =
  fn(List(String), List(String), Vars) -> Result(List(String), ModifierError)

/// A modifier definition.
pub type Modifier {
  Modifier(
    /// The name of the modifier, as used in templates.
    name: String,
    /// Alternative (usually shorter) names.
    aliases: List(String),
    /// Usage description, i.E. for help texts.
    description: String,
    /// The function applying the modifier.
    apply: ApplyFn,
  )
}
