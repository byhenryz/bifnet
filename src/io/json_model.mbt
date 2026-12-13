///|
fn trim_leading_ws(s : String) -> Char? {
  for ch in s {
    if ch != ' ' && ch != '\t' && ch != '\r' && ch != '\n' {
      return Some(ch)
    }
  }
  None
}

///|
/// Parse a Bayesian network from JSON format:
/// `{ "name": "...", "variables": [{"name": "...", "states": [...]}], "probabilities": [{"child": "...", "parents": [...], "table": [...]}] }`
pub fn parse_model_json(text : String) -> Result[@model.BayesNet, IoError] {
  let root = @json.parse(text[:]) catch {
    _ => return Err(JsonSyntax("invalid JSON model document"))
  }
  guard root is Object(fields) else {
    return Err(InvalidSchema("JSON model root must be an object"))
  }
  let name = match fields.get("name") {
    Some(String(s)) => s
    None => "unknown"
    _ => return Err(InvalidSchema("'name' field must be a string"))
  }
  guard fields.get("variables") is Some(Array(var_entries)) else {
    return Err(InvalidSchema("JSON model requires a 'variables' array"))
  }
  let raw_vars : Array[@model.RawVariable] = []
  for entry in var_entries {
    guard entry is Object(vf) else {
      return Err(InvalidSchema("each variable entry must be an object"))
    }
    guard vf.get("name") is Some(String(vname)) else {
      return Err(InvalidSchema("variable entry missing string 'name'"))
    }
    guard vf.get("states") is Some(Array(st_entries)) else {
      return Err(
        InvalidSchema("variable '" + vname + "' missing 'states' array"),
      )
    }
    let states : Array[String] = []
    for st in st_entries {
      guard st is String(sname) else {
        return Err(
          InvalidSchema("state name in '" + vname + "' must be a string"),
        )
      }
      states.push(sname)
    }
    raw_vars.push({ name: vname, states })
  }

  let prob_entries = match fields.get("probabilities") {
    Some(Array(arr)) => arr
    None =>
      match fields.get("cpts") {
        Some(Array(arr)) => arr
        _ =>
          return Err(
            InvalidSchema("JSON model requires a 'probabilities' array"),
          )
      }
    _ => return Err(InvalidSchema("'probabilities' must be an array"))
  }

  let raw_cpts : Array[@model.RawCpt] = []
  for entry in prob_entries {
    guard entry is Object(pf) else {
      return Err(InvalidSchema("each probability entry must be an object"))
    }
    guard pf.get("child") is Some(String(child)) else {
      return Err(InvalidSchema("probability entry missing string 'child'"))
    }
    let parents : Array[String] = []
    match pf.get("parents") {
      None => ()
      Some(Array(p_entries)) =>
        for p in p_entries {
          guard p is String(pname) else {
            return Err(
              InvalidSchema(
                "parent name in probability of '" + child + "' must be a string",
              ),
            )
          }
          parents.push(pname)
        }
      _ =>
        return Err(
          InvalidSchema(
            "'parents' in probability of '" + child + "' must be an array",
          ),
        )
    }
    guard pf.get("table") is Some(Array(t_entries)) else {
      return Err(
        InvalidSchema("probability of '" + child + "' missing 'table' array"),
      )
    }
    let table : Array[Double] = []
    for t in t_entries {
      guard t is Number(val, ..) else {
        return Err(
          InvalidSchema(
            "CPT table entry for '" + child + "' must be a number",
          ),
        )
      }
      table.push(val)
    }
    raw_cpts.push({ child, parents, table })
  }

  match @model.BayesNet::from_parts(name, raw_vars, raw_cpts) {
    Ok(net) => Ok(net)
    Err(e) => Err(ModelErr(e))
  }
}

///|
/// Auto-detect and parse either a JSON Bayesian network (starts with `{`) or a `.bif` model.
pub fn parse_model_auto(text : String) -> Result[@model.BayesNet, IoError] {
  match trim_leading_ws(text) {
    Some('{') => parse_model_json(text)
    _ =>
      match @model.parse_bif(text) {
        Ok(net) => Ok(net)
        Err(e) => Err(ModelErr(e))
      }
  }
}

///|
/// Format a `BayesNet` into canonical deterministic JSON.
pub fn format_model_json(net : @model.BayesNet) -> String {
  let buf = StringBuilder::new()
  buf.write_string("{\n  \"name\": ")
  write_json_string(buf, net.name)
  buf.write_string(",\n  \"variables\": [\n")
  for i, v in net.vars {
    if i > 0 {
      buf.write_string(",\n")
    }
    buf.write_string("    {\"name\": ")
    write_json_string(buf, v.name)
    buf.write_string(", \"states\": ")
    write_json_string_array(buf, v.states)
    buf.write_char('}')
  }
  buf.write_string("\n  ],\n  \"probabilities\": [\n")
  for i, cpt in net.cpts {
    if i > 0 {
      buf.write_string(",\n")
    }
    buf.write_string("    {\"child\": ")
    write_json_string(buf, net.vars[cpt.child].name)
    buf.write_string(", \"parents\": ")
    let p_names = cpt.parents.map(p => net.vars[p].name)
    write_json_string_array(buf, p_names)
    buf.write_string(", \"table\": [")
    for j, val in cpt.table {
      if j > 0 {
        buf.write_string(", ")
      }
      buf.write_string(format_canonical_double(val))
    }
    buf.write_string("]}")
  }
  buf.write_string("\n  ]\n}\n")
  buf.to_string()
}
