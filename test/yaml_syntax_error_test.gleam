import gleam/dynamic/decode
import gleeunit/should
import yaml/yaml

pub fn syntax_error_test() {
  should.equal(
    yaml.parse_string("a: 1\nb: [1,\nc: 2", decode.dynamic),
    Error(
      yaml.YamlError(yaml.SyntaxError(
        msg: "Unfinished flow collection",
        line: 3,
        column: 5,
      )),
    ),
  )
}
