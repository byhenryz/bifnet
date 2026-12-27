///|
fn main {
  let args = @env.args()
  let code = run(args) catch {
    InputError(message) => {
      write_console("error: " + message + "\n", stderr=true) |> ignore
      2
    }
    Rejected(message) =>
      if write_console("rejected: " + message + "\n", stderr=true) {
        1
      } else {
        2
      }
  }
  if code != 0 {
    exit_process(code)
  }
}

///|
fn emit_output(
  text : String,
  out : String?,
  model_path : String,
  extra_path : String,
) -> Unit raise CliFailure {
  match out {
    Some(out_path) => write_atomic_file(out_path, model_path, extra_path, text)
    None =>
      if !write_console(text) {
        raise InputError("cannot write output to stdout")
      }
  }
}

///|
fn load_model(path : String) -> @model.BayesNet raise CliFailure {
  let text = read_text(path)
  match @io.parse_model_auto(text) {
    Ok(net) => net
    Err(e) => raise InputError(e.message())
  }
}

///|
fn load_evidence(
  net : @model.BayesNet,
  raw : String?,
) -> Map[String, String] raise CliFailure {
  match raw {
    None => Map([])
    Some(text) =>
      match @model.parse_evidence(net, text) {
        Ok(ev) => ev
        Err(e) => raise InputError(e.message())
      }
  }
}

///|
fn handle_infer_err(err : @infer.InferError) -> Unit raise CliFailure {
  match err {
    @infer.ModelErr(e) => raise InputError(e.message())
    @infer.InvalidLimit(_) => raise InputError(err.message())
    @infer.ImpossibleEvidence(_) | @infer.TreewidthLimitExceeded(_, _) =>
      raise Rejected(err.message())
  }
}

///|
fn run(args : Array[String]) -> Int32 raise CliFailure {
  if args.length() == 2 && (args[1] == "--help" || args[1] == "-h") {
    if !write_console(usage) {
      raise InputError("cannot write usage to stdout")
    }
    return 0
  }
  if args.length() == 2 && (args[1] == "--version" || args[1] == "-V") {
    if !write_console("bifnet " + @model.version() + "\n") {
      raise InputError("cannot write version to stdout")
    }
    return 0
  }
  if args.length() < 2 {
    raise InputError("a subcommand is required\n" + usage)
  }

  let cmd = parse_cli(args)
  match cmd {
    Validate(model_path~, json~, out~) => {
      match out {
        Some(p) => check_destination(p, model_path, "")
        None => ()
      }
      let net = load_model(model_path)
      let summary = @io.summarize_network(net)
      let output = @io.format_validate_report(summary, json~)
      emit_output(output, out, model_path, "")
      0
    }
    DSep(model_path~, x~, y~, given~, json~, out~) => {
      match out {
        Some(p) => check_destination(p, model_path, "")
        None => ()
      }
      let net = load_model(model_path)
      let res = match @graph.d_separated(net, x, y, given) {
        Ok(r) => r
        Err(e) => raise InputError(e.message())
      }
      let output = @io.format_dsep_report(res, json~)
      emit_output(output, out, model_path, "")
      if res.independent {
        0
      } else {
        1
      }
    }
    MarkovBlanket(model_path~, variable~, json~, out~) => {
      match out {
        Some(p) => check_destination(p, model_path, "")
        None => ()
      }
      let net = load_model(model_path)
      let mb = match @graph.markov_blanket(net, variable) {
        Ok(b) => b
        Err(e) => raise InputError(e.message())
      }
      let output = @io.format_markov_blanket_report(variable, mb, json~)
      emit_output(output, out, model_path, "")
      0
    }
    Infer(
      model_path~,
      queries~,
      evidence~,
      method_kind~,
      max_table~,
      json~,
      out~,
    ) => {
      match out {
        Some(p) => check_destination(p, model_path, "")
        None => ()
      }
      let net = load_model(model_path)
      let ev = load_evidence(net, evidence)
      let rep_res = match method_kind {
        Jt => @infer.infer_jt(net, queries, ev, max_table~)
        Ve => @infer.infer_ve(net, queries, ev, max_table~)
      }
      let report = match rep_res {
        Ok(r) => r
        Err(e) => {
          handle_infer_err(e)
          abort("unreachable")
        }
      }
      let output = @io.format_infer_report(report, json~)
      emit_output(output, out, model_path, "")
      0
    }
    Mpe(model_path~, evidence~, max_table~, json~, out~) => {
      match out {
        Some(p) => check_destination(p, model_path, "")
        None => ()
      }
      let net = load_model(model_path)
      let ev = load_evidence(net, evidence)
      let report = match @infer.solve_mpe(net, ev, max_table~) {
        Ok(r) => r
        Err(e) => {
          handle_infer_err(e)
          abort("unreachable")
        }
      }
      let output = @io.format_mpe_report(report, json~)
      emit_output(output, out, model_path, "")
      0
    }
    Verify(model_path~, report_path~, evidence~, json~, out~) => {
      match out {
        Some(p) => check_destination(p, model_path, report_path)
        None => ()
      }
      let net = load_model(model_path)
      let report_text = read_text(report_path)
      let parsed = match @io.parse_report_json(report_text) {
        Ok(p) => p
        Err(e) => raise InputError(e.message())
      }
      let (report_kind, vr) = match parsed {
        @io.InferRep(inf_rep) => {
          let ev = match evidence {
            Some(_) => load_evidence(net, evidence)
            None =>
              match @model.resolve_evidence(net, inf_rep.evidence) {
                Ok(_) => inf_rep.evidence
                Err(e) => raise InputError(e.message())
              }
          }
          ("infer", @infer.verify_infer_bruteforce(net, ev, inf_rep))
        }
        @io.MpeRep(mpe_rep) => {
          let ev = match evidence {
            Some(_) => load_evidence(net, evidence)
            None =>
              match @model.resolve_evidence(net, mpe_rep.evidence) {
                Ok(_) => mpe_rep.evidence
                Err(e) => raise InputError(e.message())
              }
          }
          ("mpe", @infer.verify_mpe_bruteforce(net, ev, mpe_rep))
        }
        @io.DSepRep(dsep_rep) => {
          if evidence is Some(_) {
            raise InputError(
              "--evidence is not used when verifying a dsep report",
            )
          }
          ("dsep", @infer.verify_dsep_report(net, dsep_rep))
        }
      }
      let output = @io.format_verify_report(report_kind, vr, json~)
      emit_output(output, out, model_path, report_path)
      if vr.passed {
        0
      } else {
        1
      }
    }
  }
}
