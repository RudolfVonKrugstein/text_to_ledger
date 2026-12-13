import gleam/dict
import gleam/list
import gleeunit/should
import template/parser/parser
import template/template

fn render(input: String, vars: List(#(String, List(String)))) {
  let assert Ok(t) = parser.run(input)
  template.render(t, dict.from_list(vars))
}

fn render_one(input: String, value: String) {
  render(input, [#("v", [value])])
}

// --- amount ---------------------------------------------------------------

pub fn amount_formats_test() {
  [
    #("{v|amount(de)}", "1.234,56", "1234.56"),
    #("{v|amount(de)}", "0,05", "0.05"),
    #("{v|amount(de)}", "12", "12"),
    #("{v|amount(de)}", "-1.234.567,89", "-1234567.89"),
    #("{v|amount(de)}", "1.234,56-", "-1234.56"),
    #("{v|amount(de)}", "+ 3,10", "3.10"),
    #("{v|amount(de)}", " 7,00 ", "7.00"),
    #("{v|amount(en)}", "1,234.56", "1234.56"),
    #("{v|amount(ch)}", "1'234.56", "1234.56"),
    #("{v|amount(fr)}", "1 234,56", "1234.56"),
    #("{v|amount(fr)}", "1\u{00A0}234,56", "1234.56"),
    #("{v|amount(\\,,.)}", "1.234,56", "1234.56"),
    #("{v|amount(.,)}", "1234.56", "1234.56"),
  ]
  |> list.each(fn(c) { render_one(c.0, c.1) |> should.equal(Ok(c.2)) })
}

pub fn amount_invalid_test() {
  [
    #("{v|amount(de)}", "1,234.56"),
    #("{v|amount(de)}", "12,34,56"),
    #("{v|amount(de)}", "1.23,45"),
    #("{v|amount(de)}", "abc"),
    #("{v|amount(de)}", ""),
    #("{v|amount(de)}", "12,"),
    #("{v|amount(en)}", "1.234,56"),
  ]
  |> list.each(fn(c) {
    let assert Error(template.ModApplyError(mod: "amount", ..)) =
      render_one(c.0, c.1)
  })
}

pub fn amount_parameter_error_test() {
  let assert Error(template.ModParameterError(mod: "amount", ..)) =
    render_one("{v|amount(xx)}", "1")
  let assert Error(template.ModParameterError(mod: "amount", ..)) =
    render_one("{v|amount}", "1")
}

pub fn amount_all_values_test() {
  render("{v|amount(de)|c(;)}", [#("v", ["1,00", "2.000,50"])])
  |> should.equal(Ok("1.00;2000.50"))
}

// --- sign -----------------------------------------------------------------

pub fn sign_test() {
  let template = "{a|amount(de)|sign(s,H,S)} EUR"
  render(template, [#("a", ["1.234,56"]), #("s", ["H"])])
  |> should.equal(Ok("1234.56 EUR"))
  render(template, [#("a", ["1.234,56"]), #("s", ["S"])])
  |> should.equal(Ok("-1234.56 EUR"))
  render(template, [#("a", ["1.234,56-"]), #("s", ["S"])])
  |> should.equal(Ok("1234.56 EUR"))
  render(template, [#("a", ["1,00"]), #("s", [" S "])])
  |> should.equal(Ok("-1.00 EUR"))
}

pub fn sign_errors_test() {
  let template = "{a|sign(s,H,S)}"
  let assert Error(template.ModApplyError(mod: "sign", ..)) =
    render(template, [#("a", ["1"]), #("s", ["X"])])
  let assert Error(template.ModApplyError(mod: "sign", ..)) =
    render(template, [#("a", ["1"])])
  let assert Error(template.ModParameterError(mod: "sign", ..)) =
    render("{a|sign(s,H)}", [#("a", ["1"]), #("s", ["H"])])
}

// --- date -----------------------------------------------------------------

pub fn date_formats_test() {
  [
    #("{v|date(dd.mm.yyyy)}", "05.03.2025", "05.03.2025"),
    #("{v|date(d.m.yyyy)}", "5.3.2025", "05.03.2025"),
    #("{v|date(yyyy-mm-dd)}", "2025-03-05", "05.03.2025"),
    #("{v|date(m/d/yyyy)}", "3/5/2025", "05.03.2025"),
    #("{v|date(dd.mm.yy)}", "05.03.25", "05.03.2025"),
    #("{v|date(yyyymmdd)}", "20250305", "05.03.2025"),
    #("{v|date(dd.mm.)}", "05.03.", "05.03."),
    #("{v|date(dd.mm)}", "05.03", "05.03."),
    #("{v|date(mm/yyyy)}", "03/2025", "03.2025"),
    #("{v|date(yyyy)}", "2025", "2025"),
    #("{v|date(dd.mm.yyyy)}", " 05.03.2025 ", "05.03.2025"),
  ]
  |> list.each(fn(c) { render_one(c.0, c.1) |> should.equal(Ok(c.2)) })
}

pub fn date_invalid_test() {
  [
    #("{v|date(dd.mm.yyyy)}", "5.3.2025"),
    #("{v|date(dd.mm.yyyy)}", "05-03-2025"),
    #("{v|date(dd.mm.yyyy)}", "32.03.2025"),
    #("{v|date(dd.mm.yyyy)}", "05.13.2025"),
    #("{v|date(dd.mm.yyyy)}", "05.03.2025 extra"),
    #("{v|date(yyyy-mm-dd)}", "2025.03.05"),
  ]
  |> list.each(fn(c) {
    let assert Error(template.ModApplyError(mod: "date", ..)) =
      render_one(c.0, c.1)
  })
}

pub fn date_pattern_error_test() {
  [
    "{v|date(ddd.mm.yyyy)}", "{v|date(dd.mm.yyy)}", "{v|date(dd.dd.yyyy)}",
    "{v|date(dd.yyyy)}", "{v|date(...)}", "{v|date}",
  ]
  |> list.each(fn(t) {
    let assert Error(template.ModParameterError(mod: "date", ..)) =
      render_one(t, "05.03.2025")
  })
}

// --- registry ---------------------------------------------------------------

pub fn unknown_mod_test() {
  render_one("{v|nope}", "x")
  |> should.equal(Error(template.UnkownModError("nope")))
}

pub fn aliases_test() {
  render_one("{v|r(a,b)}", "aa") |> should.equal(Ok("bb"))
  render_one("{v|replace(a,b)}", "aa") |> should.equal(Ok("bb"))
  render("{w|d(x)}", []) |> should.equal(Ok("x"))
  render("{v|c(-)}", [#("v", ["1", "2"])]) |> should.equal(Ok("1-2"))
}
