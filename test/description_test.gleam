import description
import gleeunit/should

pub fn format_details_test() {
  should.equal(
    description.format_details(
      [#("file", "a.txt"), #("text", "\nline 1\nline 2"), #("multi", "a\nb")],
      "  ",
    ),
    ["  file: a.txt", "  text:\n    line 1\n    line 2", "  multi: a\n    b"],
  )
}

pub fn to_string_test() {
  should.equal(
    description.new("it failed")
      |> description.with("rule", "r")
      |> description.within([#("file", "f")])
      |> description.to_string,
    "it failed\n  file: f\n  rule: r",
  )
}

pub fn excerpt_test() {
  should.equal(
    description.excerpt("\n   \n  01.02. Rent  \nmore"),
    "01.02. Rent",
  )
  should.equal(description.excerpt(" \n"), "(empty)")
}

pub fn first_lines_test() {
  should.equal(description.first_lines("a\nb\nc", 2), "a\nb\n… (1 more lines)")
  should.equal(description.first_lines("a\nb", 2), "a\nb")
}

pub fn shorten_test() {
  should.equal(description.shorten("ab\ncd", 10), "ab⏎cd")
  should.equal(description.shorten("abcdef", 3), "abc…")
}
