import decode_ext
import dot_env/env
import gleam/dynamic/decode
import gleam/option.{None, Some}
import simplifile

/// A String, that can also be loaded from an external source
pub fn decoder() {
  decode_ext.by_shape(
    expected: "a string or a mapping with 'env_var' or 'file'",
    zero: "",
    cases: [
      #(decode_ext.StringShape, decode.string),
      #(decode_ext.MapShape, {
        use env_var <- decode.optional_field(
          "env_var",
          None,
          decode.optional(decode.string),
        )
        use file <- decode.optional_field(
          "file",
          None,
          decode.optional(decode.string),
        )
        case env_var, file {
          Some(var), None ->
            case env.get_string(var) {
              Ok(s) -> decode.success(s)
              Error(e) ->
                decode.failure(
                  "",
                  "unable to load env var " <> var <> ": " <> e,
                )
            }
          None, Some(file) ->
            case simplifile.read(file) {
              Ok(s) -> decode.success(s)
              Error(e) ->
                decode.failure(
                  "",
                  "unable to load "
                    <> file
                    <> ": "
                    <> simplifile.describe_error(e),
                )
            }
          _, _ ->
            decode.failure("", "a mapping with either 'env_var' or 'file'")
        }
      }),
    ],
  )
}
