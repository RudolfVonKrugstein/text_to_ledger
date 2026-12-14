import gleam/int
import nibble
import nibble/lexer as nibble_lexer
import template/parser/lexer

/// Errors, that can occure during parsing.
/// Basicly the errors from the nibble lexer and parser are passed through.
pub type Error {
  /// And error occured during lexing.,
  LexerError(nibble_lexer.Error)
  /// An error occured during parsing.
  ParseError(List(nibble.DeadEnd(lexer.Token, Nil)))
}

/// A human readable description of the error.
pub fn to_string(error: Error) -> String {
  case error {
    LexerError(nibble_lexer.NoMatchFound(row: _, col:, lexeme:)) ->
      "unexpected '" <> lexeme <> "' at position " <> int.to_string(col)
    ParseError([]) -> "unable to parse"
    ParseError([nibble.DeadEnd(pos:, problem:, context: _), ..]) ->
      problem_string(problem, pos.col_start)
  }
}

fn problem_string(problem: nibble.Error(lexer.Token), col: Int) -> String {
  let at = " at position " <> int.to_string(col)
  case problem {
    nibble.EndOfInput -> "template ends unexpectedly, missing '}' or ')'?"
    nibble.Expected(expected, got:) ->
      "expected "
      <> expected_string(expected)
      <> ", found "
      <> token_string(got)
      <> at
    nibble.Unexpected(token) -> "unexpected " <> token_string(token) <> at
    nibble.Custom(msg) -> msg <> at
    nibble.BadParser(msg) -> msg <> at
  }
}

/// `nibble.token` names the expected token by its inspected value.
fn expected_string(expected: String) -> String {
  case expected {
    "RBraceToken" -> "'}'"
    "LBraceToken" -> "'{'"
    "PipeToken" -> "'|'"
    "LParanToken" -> "'('"
    "RParanToken" -> "')'"
    "CommaToken" -> "','"
    "variable" -> "a variable name"
    "mod name" -> "a modifier name"
    other -> other
  }
}

fn token_string(token: lexer.Token) -> String {
  case token {
    lexer.WhiteSpace -> "whitespace"
    lexer.TextToken(t) | lexer.ParameterToken(t) -> "'" <> t <> "'"
    lexer.EscapedTextToken(t) | lexer.EscapedParameterToken(t) ->
      "'" <> t <> "'"
    lexer.LBraceToken -> "'{'"
    lexer.RBraceToken -> "'}'"
    lexer.VariableToken(name) | lexer.ModToken(name) -> "'" <> name <> "'"
    lexer.PipeToken -> "'|'"
    lexer.LParanToken -> "'('"
    lexer.RParanToken -> "')'"
    lexer.CommaToken -> "','"
  }
}
