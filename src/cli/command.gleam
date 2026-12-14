import argv
import clip
import clip/help
import clip/opt.{type Opt}

pub type Command {
  RunParameters(config: String, output: String)
  TestRulesParameters(config: String, extra_rules: String)
  TestExtractorParameters(
    config: String,
    file: Result(String, Nil),
    extractor: Result(String, Nil),
  )
}

fn config_opt() -> Opt(String) {
  opt.new("config") |> opt.help("path to config file")
}

fn output_opt() -> Opt(String) {
  opt.new("output") |> opt.help("path to output file")
}

fn extra_rules_opt() -> Opt(String) {
  opt.new("rules")
  |> opt.help("path to file with list of additonal rules")
}

fn run_command() -> clip.Command(Command) {
  clip.command({
    use config <- clip.parameter
    use output <- clip.parameter

    RunParameters(config:, output:)
  })
  |> clip.opt(config_opt())
  |> clip.opt(output_opt())
}

fn test_rules_command() -> clip.Command(Command) {
  clip.command({
    use config <- clip.parameter
    use extra_rules <- clip.parameter

    TestRulesParameters(config:, extra_rules:)
  })
  |> clip.opt(config_opt())
  |> clip.opt(extra_rules_opt())
}

fn test_extractor_command() -> clip.Command(Command) {
  clip.command({
    use config <- clip.parameter
    use file <- clip.parameter
    use extractor <- clip.parameter

    TestExtractorParameters(config:, file:, extractor:)
  })
  |> clip.opt(config_opt())
  |> clip.opt(
    opt.new("file")
    |> opt.help("only test files whose name or title contains this text")
    |> opt.optional,
  )
  |> clip.opt(
    opt.new("extractor")
    |> opt.help("only test the extractor with this name")
    |> opt.optional,
  )
}

fn command() -> clip.Command(Command) {
  clip.subcommands([
    #("run", run_command()),
    #("test-rules", test_rules_command()),
    #("test-extractor", test_extractor_command()),
  ])
}

pub fn parse() -> Result(Command, String) {
  command()
  |> clip.help(help.simple(
    "text_to_ledger",
    "Extract ledger information from text files",
  ))
  |> clip.run(argv.load().arguments)
}
