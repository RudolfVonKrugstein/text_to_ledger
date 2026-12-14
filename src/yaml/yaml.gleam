import decode_ext
import filepath
import glaml
import gleam/dynamic.{type Dynamic}
import gleam/dynamic/decode
import gleam/int
import gleam/list
import gleam/result
import gleam/string

pub type YamlDecodeError {
  YamlError(SyntaxError)
  ImportLoop(files: List(String))
  UnableToDecode(List(decode.DecodeError))
}

/// A syntax error in a YAML document.
pub type SyntaxError {
  SyntaxError(msg: String, line: Int, column: Int)
  UnknownSyntaxError
}

/// A human readable description of the error.
/// Several decode errors are put on separate lines.
pub fn error_string(e: YamlDecodeError) -> String {
  case e {
    YamlError(SyntaxError(msg:, line: 0, column: 0)) ->
      "YAML syntax error: " <> msg
    YamlError(SyntaxError(msg:, line:, column:)) ->
      "YAML syntax error at line "
      <> int.to_string(line)
      <> ", column "
      <> int.to_string(column)
      <> ": "
      <> msg
    YamlError(UnknownSyntaxError) -> "unknown YAML syntax error"
    UnableToDecode(errors) ->
      errors |> list.map(decode_ext.error_string) |> string.join("\n")
    ImportLoop(files) ->
      "import loop: " <> string.join(list.reverse(files), " -> ")
  }
}

// glaml (3.0.2) declares its errors as `glaml.YamlError`, but its FFI
// returns `{yaml_error, Msg, {Line, Col}}` (or
// `{yaml_error, unexpected_parsing_error}`), which does not match that
// type: pattern matching on it crashes. So the FFI is called directly
// and the error decoded from its actual shape.

@external(erlang, "yaml_ffi", "parse_file")
fn glaml_parse_file(path: String) -> Result(List(glaml.Document), Dynamic)

@external(erlang, "yaml_ffi", "parse_string")
fn glaml_parse_string(string: String) -> Result(List(glaml.Document), Dynamic)

fn syntax_error(error: Dynamic) -> YamlDecodeError {
  let decoder = {
    use msg <- decode.field(1, decode.string)
    use line <- decode.subfield([2, 0], decode.int)
    use column <- decode.subfield([2, 1], decode.int)
    decode.success(SyntaxError(msg:, line:, column:))
  }
  YamlError(decode.run(error, decoder) |> result.unwrap(UnknownSyntaxError))
}

pub fn decode_yaml(
  node: glaml.Node,
  visited_files: List(String),
) -> Result(dynamic.Dynamic, YamlDecodeError) {
  case node {
    glaml.NodeNil -> Ok(dynamic.nil())
    glaml.NodeStr(s) -> Ok(dynamic.string(s))
    glaml.NodeBool(b) -> Ok(dynamic.bool(b))
    glaml.NodeInt(i) -> Ok(dynamic.int(i))
    glaml.NodeFloat(f) -> Ok(dynamic.float(f))
    glaml.NodeSeq(l) ->
      list.try_map(l, decode_yaml(_, visited_files)) |> result.map(dynamic.list)
    glaml.NodeMap([#(glaml.NodeStr("import!"), glaml.NodeStr(file))]) -> {
      let resolved_file = case visited_files {
        [] -> file
        [current_file, ..] ->
          filepath.join(filepath.directory_name(current_file), file)
      }

      use _ <- result.try(case list.contains(visited_files, resolved_file) {
        False -> Ok(Nil)
        True -> Error(ImportLoop([resolved_file, ..visited_files]))
      })

      use nodes <- result.try(
        glaml_parse_file(resolved_file) |> result.map_error(syntax_error),
      )
      case nodes {
        [] -> Ok(dynamic.nil())
        [glaml.Document(node)] ->
          decode_yaml(node, [resolved_file, ..visited_files])
        nodes ->
          decode_yaml(
            glaml.NodeSeq(
              nodes
              |> list.map(fn(d) { d.root }),
            ),
            [resolved_file, ..visited_files],
          )
      }
    }
    glaml.NodeMap(ml) -> {
      use dlist <- result.try(
        list.try_map(ml, fn(n) {
          let #(key, value) = n
          use key <- result.try(decode_yaml(key, visited_files))
          use value <- result.try(decode_yaml(value, visited_files))
          Ok(#(key, value))
        }),
      )
      Ok(dynamic.properties(dlist))
    }
  }
}

pub fn parse_file(
  f: String,
  decoder: decode.Decoder(a),
) -> Result(List(a), YamlDecodeError) {
  use documents <- result.try(
    glaml_parse_file(f) |> result.map_error(syntax_error),
  )

  list.try_map(documents, fn(doc) {
    use d <- result.try(decode_yaml(doc.root, [f]))

    decode.run(d, decoder) |> result.map_error(UnableToDecode)
  })
}

pub fn parse_string(
  s: String,
  decoder: decode.Decoder(a),
) -> Result(List(a), YamlDecodeError) {
  use documents <- result.try(
    glaml_parse_string(s) |> result.map_error(syntax_error),
  )

  list.try_map(documents, fn(doc) {
    use d <- result.try(decode_yaml(doc.root, []))

    decode.run(d, decoder) |> result.map_error(UnableToDecode)
  })
}
