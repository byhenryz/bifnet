///|
#derive(Eq, Debug)
pub(all) struct ValidateSummary {
  network : String
  nodes : Int32
  edges : Int32
  max_in_degree : Int32
  treewidth_upper : Int32
  max_cpt_row_error : Double
  topo_order : Array[String]
}

///|
pub fn summarize_network(net : @model.BayesNet) -> ValidateSummary {
  {
    network: net.name,
    nodes: net.num_vars(),
    edges: net.edge_count,
    max_in_degree: net.max_in_degree,
    treewidth_upper: @graph.treewidth_upper_bound(net),
    max_cpt_row_error: net.max_cpt_row_error,
    topo_order: net.topo_names(),
  }
}

///|
pub fn format_validate_report(
  summary : ValidateSummary,
  json~ : Bool = false,
) -> String {
  let buf = StringBuilder::StringBuilder()
  if json {
    buf.write_string("{\n")
    buf.write_string("  \"kind\": \"validate\",\n")
    buf.write_string("  \"valid\": true,\n")
    buf.write_string("  \"network\": ")
    write_json_string(buf, summary.network)
    buf.write_string(",\n")
    buf.write_string("  \"nodes\": " + summary.nodes.to_string() + ",\n")
    buf.write_string("  \"edges\": " + summary.edges.to_string() + ",\n")
    buf.write_string(
      "  \"max_in_degree\": " + summary.max_in_degree.to_string() + ",\n",
    )
    buf.write_string(
      "  \"treewidth_upper\": " + summary.treewidth_upper.to_string() + ",\n",
    )
    buf.write_string(
      "  \"max_cpt_row_error\": " +
      format_canonical_double(summary.max_cpt_row_error) +
      ",\n",
    )
    buf.write_string("  \"topo_order\": ")
    write_json_string_array(buf, summary.topo_order)
    buf.write_string("\n}\n")
    return buf.to_string()
  }
  buf.write_string("valid: true\n")
  buf.write_string("network: " + summary.network + "\n")
  buf.write_string("nodes: " + summary.nodes.to_string() + "\n")
  buf.write_string("edges: " + summary.edges.to_string() + "\n")
  buf.write_string("max_in_degree: " + summary.max_in_degree.to_string() + "\n")
  buf.write_string(
    "treewidth_upper: " + summary.treewidth_upper.to_string() + "\n",
  )
  buf.write_string(
    "max_cpt_row_error: " +
    format_canonical_double(summary.max_cpt_row_error) +
    "\n",
  )
  buf.write_string("topo_order: " + summary.topo_order.join(", ") + "\n")
  buf.to_string()
}

///|
pub fn format_dsep_report(
  result : @graph.DSepResult,
  json~ : Bool = false,
) -> String {
  let buf = StringBuilder::StringBuilder()
  if json {
    buf.write_string("{\n")
    buf.write_string("  \"kind\": \"dsep\",\n")
    buf.write_string("  \"x\": ")
    write_json_string_array(buf, result.x)
    buf.write_string(",\n")
    buf.write_string("  \"y\": ")
    write_json_string_array(buf, result.y)
    buf.write_string(",\n")
    buf.write_string("  \"given\": ")
    write_json_string_array(buf, result.given)
    buf.write_string(",\n")
    buf.write_string(
      "  \"independent\": " +
      (if result.independent { "true" } else { "false" }) +
      ",\n",
    )
    buf.write_string("  \"witness\": ")
    match result.witness {
      None => buf.write_string("null\n")
      Some(trail) => {
        buf.write_string("{\n")
        buf.write_string("    \"nodes\": ")
        write_json_string_array(buf, trail.nodes)
        buf.write_string(",\n")
        buf.write_string("    \"edges\": ")
        let edge_strs = trail.edges.map(e => {
          match e {
            @graph.Forward => "->"
            @graph.Backward => "<-"
          }
        })
        write_json_string_array(buf, edge_strs)
        buf.write_string(",\n")
        buf.write_string("    \"trail\": ")
        write_json_string(buf, trail.format())
        buf.write_string("\n  }\n")
      }
    }
    buf.write_string("}\n")
    return buf.to_string()
  }
  buf.write_string(
    "independent: " + (if result.independent { "true" } else { "false" }) + "\n",
  )
  buf.write_string("x: " + result.x.join(", ") + "\n")
  buf.write_string("y: " + result.y.join(", ") + "\n")
  buf.write_string("given: " + result.given.join(", ") + "\n")
  match result.witness {
    Some(trail) => buf.write_string("witness: " + trail.format() + "\n")
    None => ()
  }
  buf.to_string()
}

///|
pub fn format_markov_blanket_report(
  variable : String,
  blanket : Array[String],
  json~ : Bool = false,
) -> String {
  let buf = StringBuilder::StringBuilder()
  if json {
    buf.write_string("{\n")
    buf.write_string("  \"kind\": \"markov_blanket\",\n")
    buf.write_string("  \"variable\": ")
    write_json_string(buf, variable)
    buf.write_string(",\n")
    buf.write_string("  \"markov_blanket\": ")
    write_json_string_array(buf, blanket)
    buf.write_string("\n}\n")
    return buf.to_string()
  }
  buf.write_string("variable: " + variable + "\n")
  buf.write_string("markov_blanket: " + blanket.join(", ") + "\n")
  buf.to_string()
}

///|
pub fn format_infer_report(
  report : @infer.InferReport,
  json~ : Bool = false,
) -> String {
  let buf = StringBuilder::StringBuilder()
  if json {
    buf.write_string("{\n")
    buf.write_string("  \"kind\": \"infer\",\n")
    buf.write_string("  \"method\": ")
    write_json_string(buf, report.method_name)
    buf.write_string(",\n")
    buf.write_string("  \"evidence\": ")
    write_json_string_map(buf, report.evidence)
    buf.write_string(",\n")
    buf.write_string(
      "  \"log_evidence\": " +
      format_canonical_double(report.log_evidence) +
      ",\n",
    )
    buf.write_string(
      "  \"evidence_prob\": " +
      format_canonical_double(report.evidence_prob) +
      ",\n",
    )
    buf.write_string("  \"marginals\": [\n")
    for i, m in report.marginals {
      if i > 0 {
        buf.write_string(",\n")
      }
      buf.write_string("    {\n")
      buf.write_string("      \"variable\": ")
      write_json_string(buf, m.variable)
      buf.write_string(",\n")
      buf.write_string("      \"states\": ")
      write_json_string_array(buf, m.states)
      buf.write_string(",\n")
      buf.write_string("      \"probs\": [")
      for j, p in m.probs {
        if j > 0 {
          buf.write_string(", ")
        }
        buf.write_string(format_canonical_double(p))
      }
      buf.write_string("]\n    }")
    }
    buf.write_string("\n  ]\n}\n")
    return buf.to_string()
  }
  buf.write_string("method: " + report.method_name + "\n")
  let ev_keys = sorted_map_keys(report.evidence)
  let ev_pairs = ev_keys.map(k => k + "=" + report.evidence.get(k).unwrap())
  buf.write_string("evidence: " + ev_pairs.join(", ") + "\n")
  buf.write_string(
    "log_evidence: " + format_canonical_double(report.log_evidence) + "\n",
  )
  buf.write_string(
    "evidence_prob: " + format_canonical_double(report.evidence_prob) + "\n",
  )
  for m in report.marginals {
    let entries : Array[String] = []
    for i = 0; i < m.states.length(); i = i + 1 {
      entries.push(m.states[i] + "=" + format_canonical_double(m.probs[i]))
    }
    buf.write_string("P(" + m.variable + "|E): " + entries.join(", ") + "\n")
  }
  buf.to_string()
}

///|
pub fn format_mpe_report(
  report : @infer.MpeReport,
  json~ : Bool = false,
) -> String {
  let buf = StringBuilder::StringBuilder()
  if json {
    buf.write_string("{\n")
    buf.write_string("  \"kind\": \"mpe\",\n")
    buf.write_string("  \"evidence\": ")
    write_json_string_map(buf, report.evidence)
    buf.write_string(",\n")
    buf.write_string("  \"assignment\": ")
    write_json_string_map(buf, report.assignment)
    buf.write_string(",\n")
    buf.write_string(
      "  \"log_joint\": " + format_canonical_double(report.log_joint) + ",\n",
    )
    buf.write_string(
      "  \"joint_prob\": " + format_canonical_double(report.joint_prob) + ",\n",
    )
    buf.write_string(
      "  \"log_evidence\": " +
      format_canonical_double(report.log_evidence) +
      ",\n",
    )
    buf.write_string(
      "  \"cond_prob\": " + format_canonical_double(report.cond_prob) + "\n",
    )
    buf.write_string("}\n")
    return buf.to_string()
  }
  let ev_keys = sorted_map_keys(report.evidence)
  let ev_pairs = ev_keys.map(k => k + "=" + report.evidence.get(k).unwrap())
  buf.write_string("evidence: " + ev_pairs.join(", ") + "\n")
  let as_keys = sorted_map_keys(report.assignment)
  let as_pairs = as_keys.map(k => k + "=" + report.assignment.get(k).unwrap())
  buf.write_string("assignment: " + as_pairs.join(", ") + "\n")
  buf.write_string(
    "log_joint: " + format_canonical_double(report.log_joint) + "\n",
  )
  buf.write_string(
    "joint_prob: " + format_canonical_double(report.joint_prob) + "\n",
  )
  buf.write_string(
    "log_evidence: " + format_canonical_double(report.log_evidence) + "\n",
  )
  buf.write_string(
    "cond_prob: " + format_canonical_double(report.cond_prob) + "\n",
  )
  buf.to_string()
}

///|
pub fn format_verify_report(
  report_kind : String,
  result : @infer.VerifyResult,
  json~ : Bool = false,
) -> String {
  let buf = StringBuilder::StringBuilder()
  if json {
    buf.write_string("{\n")
    buf.write_string("  \"kind\": \"verify\",\n")
    buf.write_string("  \"report_kind\": ")
    write_json_string(buf, report_kind)
    buf.write_string(",\n")
    buf.write_string(
      "  \"passed\": " + (if result.passed { "true" } else { "false" }) + ",\n",
    )
    buf.write_string(
      "  \"max_abs_error\": " +
      format_canonical_double(result.max_abs_error) +
      ",\n",
    )
    buf.write_string("  \"reason\": ")
    write_json_string(buf, result.reason)
    buf.write_string("\n}\n")
    return buf.to_string()
  }
  buf.write_string(
    "passed: " + (if result.passed { "true" } else { "false" }) + "\n",
  )
  buf.write_string("report_kind: " + report_kind + "\n")
  buf.write_string(
    "max_abs_error: " + format_canonical_double(result.max_abs_error) + "\n",
  )
  buf.write_string("reason: " + result.reason + "\n")
  buf.to_string()
}

///|
#derive(Eq, Debug)
pub(all) enum ParsedReport {
  InferRep(@infer.InferReport)
  MpeRep(@infer.MpeReport)
  DSepRep(@graph.DSepResult)
}

///|
fn parse_string_array_field(
  fields : Map[String, Json],
  key : String,
) -> Result[Array[String], IoError] {
  guard fields.get(key) is Some(Array(arr)) else {
    return Err(InvalidSchema("missing array field '" + key + "'"))
  }
  let out : Array[String] = []
  for item in arr {
    guard item is String(s) else {
      return Err(InvalidSchema("field '" + key + "' must contain strings"))
    }
    out.push(s)
  }
  Ok(out)
}

///|
fn parse_string_map_field(
  fields : Map[String, Json],
  key : String,
) -> Result[Map[String, String], IoError] {
  match fields.get(key) {
    None => Ok(Map([]))
    Some(Object(obj)) => {
      let out : Map[String, String] = Map([])
      for k, v in obj {
        guard v is String(s) else {
          return Err(
            InvalidSchema(
              "object field '" + key + "." + k + "' must be a string",
            ),
          )
        }
        out[k] = s
      }
      Ok(out)
    }
    _ => Err(InvalidSchema("field '" + key + "' must be an object"))
  }
}

///|
fn parse_number_field(
  fields : Map[String, Json],
  key : String,
) -> Result[Double, IoError] {
  guard fields.get(key) is Some(Number(n, ..)) else {
    return Err(InvalidSchema("missing numeric field '" + key + "'"))
  }
  Ok(n)
}

///|
/// Parse a JSON report generated by `infer --json`, `mpe --json`, or `dsep --json`
/// for independent `verify`.
pub fn parse_report_json(text : String) -> Result[ParsedReport, IoError] {
  let root = @json.parse(text[:]) catch {
    _ => return Err(JsonSyntax("invalid JSON report"))
  }
  guard root is Object(fields) else {
    return Err(InvalidSchema("report root must be a JSON object"))
  }
  let kind = match fields.get("kind") {
    Some(String(k)) => k
    None =>
      if fields.contains("marginals") {
        "infer"
      } else if fields.contains("assignment") {
        "mpe"
      } else if fields.contains("independent") {
        "dsep"
      } else {
        return Err(InvalidSchema("cannot determine report 'kind'"))
      }
    _ => return Err(InvalidSchema("'kind' must be a string"))
  }

  match kind {
    "infer" => {
      let method_name = match fields.get("method") {
        Some(String(m)) => m
        None => "jt"
        _ => return Err(InvalidSchema("'method' must be a string"))
      }
      let evidence = match parse_string_map_field(fields, "evidence") {
        Ok(m) => m
        Err(e) => return Err(e)
      }
      let log_evidence = match parse_number_field(fields, "log_evidence") {
        Ok(v) => v
        Err(e) => return Err(e)
      }
      let evidence_prob = match parse_number_field(fields, "evidence_prob") {
        Ok(v) => v
        Err(e) => return Err(e)
      }
      guard fields.get("marginals") is Some(Array(m_arr)) else {
        return Err(InvalidSchema("infer report missing 'marginals' array"))
      }
      let marginals : Array[@infer.Marginal] = []
      for item in m_arr {
        guard item is Object(mf) else {
          return Err(InvalidSchema("each marginal must be an object"))
        }
        guard mf.get("variable") is Some(String(var_name)) else {
          return Err(InvalidSchema("marginal missing 'variable'"))
        }
        let states = match parse_string_array_field(mf, "states") {
          Ok(s) => s
          Err(e) => return Err(e)
        }
        guard mf.get("probs") is Some(Array(p_arr)) else {
          return Err(InvalidSchema("marginal missing 'probs' array"))
        }
        let probs : Array[Double] = []
        for p in p_arr {
          guard p is Number(val, ..) else {
            return Err(InvalidSchema("marginal probability must be a number"))
          }
          probs.push(val)
        }
        marginals.push({ variable: var_name, states, probs, })
      }
      Ok(
        InferRep({
          method_name,
          evidence,
          log_evidence,
          evidence_prob,
          marginals,
        }),
      )
    }
    "mpe" => {
      let evidence = match parse_string_map_field(fields, "evidence") {
        Ok(m) => m
        Err(e) => return Err(e)
      }
      guard fields.get("assignment") is Some(Object(_)) else {
        return Err(InvalidSchema("mpe report missing 'assignment' object"))
      }
      let assignment = match parse_string_map_field(fields, "assignment") {
        Ok(m) => m
        Err(e) => return Err(e)
      }
      let log_joint = match parse_number_field(fields, "log_joint") {
        Ok(v) => v
        Err(e) => return Err(e)
      }
      let joint_prob = match parse_number_field(fields, "joint_prob") {
        Ok(v) => v
        Err(e) => return Err(e)
      }
      let log_evidence = match fields.get("log_evidence") {
        Some(Number(v, ..)) => v
        None => 0.0
        _ => return Err(InvalidSchema("'log_evidence' must be a number"))
      }
      let cond_prob = match parse_number_field(fields, "cond_prob") {
        Ok(v) => v
        Err(e) => return Err(e)
      }
      Ok(
        MpeRep({
          evidence,
          assignment,
          log_joint,
          joint_prob,
          log_evidence,
          cond_prob,
        }),
      )
    }
    "dsep" => {
      let x = match parse_string_array_field(fields, "x") {
        Ok(a) => a
        Err(e) => return Err(e)
      }
      let y = match parse_string_array_field(fields, "y") {
        Ok(a) => a
        Err(e) => return Err(e)
      }
      let given = match fields.get("given") {
        None => []
        Some(_) =>
          match parse_string_array_field(fields, "given") {
            Ok(a) => a
            Err(e) => return Err(e)
          }
      }
      guard fields.get("independent") is Some(True | False) else {
        return Err(InvalidSchema("dsep report missing boolean 'independent'"))
      }
      let independent = fields.get("independent") is Some(True)
      let witness : @graph.ActiveTrail? = match fields.get("witness") {
        None | Some(Null) => None
        Some(Object(wf)) => {
          let nodes = match parse_string_array_field(wf, "nodes") {
            Ok(a) => a
            Err(e) => return Err(e)
          }
          let edge_strs = match parse_string_array_field(wf, "edges") {
            Ok(a) => a
            Err(e) => return Err(e)
          }
          let edges : Array[@graph.EdgeDir] = []
          for es in edge_strs {
            if es == "->" {
              edges.push(@graph.Forward)
            } else if es == "<-" {
              edges.push(@graph.Backward)
            } else {
              return Err(InvalidSchema("invalid witness edge direction: " + es))
            }
          }
          Some({ nodes, edges, })
        }
        _ => return Err(InvalidSchema("'witness' must be null or an object"))
      }
      Ok(DSepRep({ x, y, given, independent, witness, }))
    }
    _ => Err(InvalidSchema("unsupported report kind: " + kind))
  }
}
