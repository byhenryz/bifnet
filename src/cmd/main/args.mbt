///|
let usage : String =
  #|Usage:
  #|  bifnet validate <model.bif|json> [--json] [--out <file>]
  #|  bifnet dsep <model> --x <vars> --y <vars> [--given <vars>] [--json] [--out <file>]
  #|  bifnet dsep <model> --markov-blanket <var> [--json] [--out <file>]
  #|  bifnet infer <model> [--query <vars>] [--evidence k=v,...] [--method jt|ve] [--max-table-size N] [--json] [--out <file>]
  #|  bifnet mpe <model> [--evidence k=v,...] [--max-table-size N] [--json] [--out <file>]
  #|  bifnet verify <model> --report <report.json> [--evidence k=v,...] [--json] [--out <file>]
  #|

///|
enum InferMethod {
  Jt
  Ve
}

///|
enum Command {
  Validate(model_path~ : String, json~ : Bool, out~ : String?)
  DSep(
    model_path~ : String,
    x~ : Array[String],
    y~ : Array[String],
    given~ : Array[String],
    json~ : Bool,
    out~ : String?,
  )
  MarkovBlanket(
    model_path~ : String,
    variable~ : String,
    json~ : Bool,
    out~ : String?,
  )
  Infer(
    model_path~ : String,
    queries~ : Array[String],
    evidence~ : String?,
    method_kind~ : InferMethod,
    max_table~ : Int32,
    json~ : Bool,
    out~ : String?,
  )
  Mpe(
    model_path~ : String,
    evidence~ : String?,
    max_table~ : Int32,
    json~ : Bool,
    out~ : String?,
  )
  Verify(
    model_path~ : String,
    report_path~ : String,
    evidence~ : String?,
    json~ : Bool,
    out~ : String?,
  )
}

///|
fn trim_ws(s : String) -> String {
  let chars = s.to_array()
  let mut start = 0
  let mut end = chars.length()
  while start < end &&
        (
          chars[start] == ' ' ||
          chars[start] == '\t' ||
          chars[start] == '\r' ||
          chars[start] == '\n'
        ) {
    start = start + 1
  }
  while end > start &&
        (
          chars[end - 1] == ' ' ||
          chars[end - 1] == '\t' ||
          chars[end - 1] == '\r' ||
          chars[end - 1] == '\n'
        ) {
    end = end - 1
  }
  let buf = StringBuilder::StringBuilder()
  for i = start; i < end; i = i + 1 {
    buf.write_char(chars[i])
  }
  buf.to_string()
}

///|
fn split_csv_vars(
  raw : String,
  allow_empty : Bool,
  flag_name : String,
) -> Array[String] raise CliFailure {
  let trimmed = trim_ws(raw)
  if trimmed.is_empty() {
    if allow_empty {
      return []
    }
    raise InputError("option " + flag_name + " requires at least one variable")
  }
  let out : Array[String] = []
  let buf = StringBuilder::StringBuilder()
  for ch in trimmed {
    if ch == ',' {
      let item = trim_ws(buf.to_string())
      if item.is_empty() {
        raise InputError("empty variable name in " + flag_name)
      }
      out.push(item)
      buf.reset()
    } else {
      buf.write_char(ch)
    }
  }
  let last = trim_ws(buf.to_string())
  if last.is_empty() {
    raise InputError("empty variable name in " + flag_name)
  }
  out.push(last)
  out
}

///|
fn parse_pos_int(s : String, flag_name : String) -> Int32 raise CliFailure {
  if s.is_empty() {
    raise InputError("expected positive integer for " + flag_name)
  }
  let mut acc = 0
  for ch in s {
    if ch < '0' || ch > '9' {
      raise InputError(
        "expected positive integer for " + flag_name + ", got '" + s + "'",
      )
    }
    let d = ch.to_int() - '0'.to_int()
    if acc > (2147483647 - d) / 10 {
      raise InputError("integer overflow for " + flag_name + ": " + s)
    }
    acc = acc * 10 + d
  }
  if acc < 1 {
    raise InputError(flag_name + " must be >= 1")
  }
  acc
}

///|
fn parse_options(
  args : Array[String],
  start : Int32,
  allowed_value_flags : Array[String],
  allowed_bool_flags : Array[String],
) -> (Array[String], Map[String, String], Map[String, Bool]) raise CliFailure {
  let positionals : Array[String] = []
  let values : Map[String, String] = Map([])
  let bools : Map[String, Bool] = Map([])
  let mut i = start
  while i < args.length() {
    let arg = args[i]
    if arg.length() >= 2 && arg[0] == '-' && arg[1] == '-' {
      if allowed_bool_flags.contains(arg) {
        if bools.contains(arg) {
          raise InputError("duplicate flag: " + arg)
        }
        bools[arg] = true
        i = i + 1
      } else if allowed_value_flags.contains(arg) {
        if values.contains(arg) {
          raise InputError("duplicate option: " + arg)
        }
        if i + 1 >= args.length() {
          raise InputError("missing value for option: " + arg)
        }
        values[arg] = args[i + 1]
        i = i + 2
      } else {
        raise InputError("unknown option: " + arg)
      }
    } else if arg.length() >= 1 && arg[0] == '-' && arg != "-" {
      raise InputError("unknown option: " + arg)
    } else {
      positionals.push(arg)
      i = i + 1
    }
  }
  (positionals, values, bools)
}

///|
fn require_single_model(
  positionals : Array[String],
  cmd_name : String,
) -> String raise CliFailure {
  if positionals.length() != 1 {
    raise InputError(
      "subcommand '" +
      cmd_name +
      "' requires exactly one <model> file path (got " +
      positionals.length().to_string() +
      ")",
    )
  }
  positionals[0]
}

///|
fn parse_cli(args : Array[String]) -> Command raise CliFailure {
  let sub = args[1]
  match sub {
    "validate" => {
      let (pos, vals, bools) = parse_options(args, 2, ["--out"], ["--json"])
      let model_path = require_single_model(pos, "validate")
      Validate(
        model_path~,
        json=bools.contains("--json"),
        out=vals.get("--out"),
      )
    }
    "dsep" => {
      let (pos, vals, bools) = parse_options(
        args,
        2,
        ["--x", "--y", "--given", "--markov-blanket", "--out"],
        ["--json"],
      )
      let model_path = require_single_model(pos, "dsep")
      let json = bools.contains("--json")
      let out = vals.get("--out")
      match vals.get("--markov-blanket") {
        Some(raw_var) => {
          if vals.contains("--x") ||
            vals.contains("--y") ||
            vals.contains("--given") {
            raise InputError(
              "--markov-blanket cannot be combined with --x, --y, or --given",
            )
          }
          let variable = trim_ws(raw_var)
          if variable.is_empty() {
            raise InputError("--markov-blanket requires a variable name")
          }
          MarkovBlanket(model_path~, variable~, json~, out~)
        }
        None => {
          let raw_x = match vals.get("--x") {
            Some(v) => v
            None =>
              raise InputError(
                "dsep requires --x and --y (or --markov-blanket)",
              )
          }
          let raw_y = match vals.get("--y") {
            Some(v) => v
            None =>
              raise InputError(
                "dsep requires --x and --y (or --markov-blanket)",
              )
          }
          let x = split_csv_vars(raw_x, false, "--x")
          let y = split_csv_vars(raw_y, false, "--y")
          let given = match vals.get("--given") {
            Some(v) => split_csv_vars(v, true, "--given")
            None => []
          }
          DSep(model_path~, x~, y~, given~, json~, out~)
        }
      }
    }
    "infer" => {
      let (pos, vals, bools) = parse_options(
        args,
        2,
        ["--query", "--evidence", "--method", "--max-table-size", "--out"],
        ["--json"],
      )
      let model_path = require_single_model(pos, "infer")
      let queries = match vals.get("--query") {
        Some(v) => split_csv_vars(v, false, "--query")
        None => []
      }
      let method_kind = match vals.get("--method") {
        None | Some("jt") => Jt
        Some("ve") => Ve
        Some(other) =>
          raise InputError(
            "invalid --method '" + other + "' (expected 'jt' or 've')",
          )
      }
      let max_table = match vals.get("--max-table-size") {
        Some(v) => parse_pos_int(v, "--max-table-size")
        None => @infer.default_max_table_size
      }
      Infer(
        model_path~,
        queries~,
        evidence=vals.get("--evidence"),
        method_kind~,
        max_table~,
        json=bools.contains("--json"),
        out=vals.get("--out"),
      )
    }
    "mpe" => {
      let (pos, vals, bools) = parse_options(
        args,
        2,
        ["--evidence", "--max-table-size", "--out"],
        ["--json"],
      )
      let model_path = require_single_model(pos, "mpe")
      let max_table = match vals.get("--max-table-size") {
        Some(v) => parse_pos_int(v, "--max-table-size")
        None => @infer.default_max_table_size
      }
      Mpe(
        model_path~,
        evidence=vals.get("--evidence"),
        max_table~,
        json=bools.contains("--json"),
        out=vals.get("--out"),
      )
    }
    "verify" => {
      let (pos, vals, bools) = parse_options(
        args,
        2,
        ["--report", "--evidence", "--out"],
        ["--json"],
      )
      let model_path = require_single_model(pos, "verify")
      let report_path = match vals.get("--report") {
        Some(p) => p
        None => raise InputError("verify requires --report <report.json>")
      }
      Verify(
        model_path~,
        report_path~,
        evidence=vals.get("--evidence"),
        json=bools.contains("--json"),
        out=vals.get("--out"),
      )
    }
    _ => raise InputError("unknown subcommand '" + sub + "'\n" + usage)
  }
}
