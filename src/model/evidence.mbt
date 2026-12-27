///|
fn trim_ascii(s : String) -> String {
  let chars = s.to_array()
  let mut start = 0
  let mut end = chars.length()
  while start < end && is_ws(chars[start]) {
    start = start + 1
  }
  while end > start && is_ws(chars[end - 1]) {
    end = end - 1
  }
  if start == 0 && end == chars.length() {
    return s
  }
  let buf = StringBuilder::StringBuilder()
  for i = start; i < end; i = i + 1 {
    buf.write_char(chars[i])
  }
  buf.to_string()
}

///|
fn split_char(s : String, sep : Char) -> Array[String] {
  let parts : Array[String] = []
  let buf = StringBuilder::StringBuilder()
  for ch in s {
    if ch == sep {
      parts.push(buf.to_string())
      buf.reset()
    } else {
      buf.write_char(ch)
    }
  }
  parts.push(buf.to_string())
  parts
}

///|
fn split_first_eq(s : String) -> (String, String)? {
  let chars = s.to_array()
  let mut eq_pos = -1
  for i, ch in chars {
    if ch == '=' {
      eq_pos = i
      break
    }
  }
  if eq_pos < 0 {
    return None
  }
  let left = StringBuilder::StringBuilder()
  for i = 0; i < eq_pos; i = i + 1 {
    left.write_char(chars[i])
  }
  let right = StringBuilder::StringBuilder()
  for i = eq_pos + 1; i < chars.length(); i = i + 1 {
    right.write_char(chars[i])
  }
  Some((left.to_string(), right.to_string()))
}

///|
fn check_json_evidence_conflicts(text : String) -> Result[Unit, ModelError] {
  // Scan top-level JSON object keys in order to catch conflicting duplicate keys
  // before @json.parse silently overwrites earlier keys.
  let seen : Map[String, String] = Map([])
  let chars = text.to_array()
  let len = chars.length()
  let mut i = 0
  while i < len && is_ws(chars[i]) {
    i = i + 1
  }
  if i >= len || chars[i] != '{' {
    return Ok(())
  }
  i = i + 1
  while i < len {
    while i < len && (is_ws(chars[i]) || chars[i] == ',') {
      i = i + 1
    }
    if i >= len || chars[i] == '}' {
      break
    }
    if chars[i] != '"' {
      return Ok(())
    }
    let key_start = i
    i = i + 1
    while i < len && chars[i] != '"' {
      if chars[i] == '\\' {
        i = i + 2
      } else {
        i = i + 1
      }
    }
    if i >= len {
      return Ok(())
    }
    i = i + 1
    let key_raw = StringBuilder::StringBuilder()
    for k = key_start; k < i; k = k + 1 {
      key_raw.write_char(chars[k])
    }
    let key_json = @json.parse(key_raw.to_string()[:]) catch {
      _ => return Ok(())
    }
    guard key_json is String(key) else { return Ok(()) }
    while i < len && is_ws(chars[i]) {
      i = i + 1
    }
    if i >= len || chars[i] != ':' {
      return Ok(())
    }
    i = i + 1
    while i < len && is_ws(chars[i]) {
      i = i + 1
    }
    if i >= len || chars[i] != '"' {
      return Ok(())
    }
    let val_start = i
    i = i + 1
    while i < len && chars[i] != '"' {
      if chars[i] == '\\' {
        i = i + 2
      } else {
        i = i + 1
      }
    }
    if i >= len {
      return Ok(())
    }
    i = i + 1
    let val_raw = StringBuilder::StringBuilder()
    for k = val_start; k < i; k = k + 1 {
      val_raw.write_char(chars[k])
    }
    let val_json = @json.parse(val_raw.to_string()[:]) catch {
      _ => return Ok(())
    }
    guard val_json is String(value) else { return Ok(()) }
    match seen.get(key) {
      Some(prev) =>
        if prev != value {
          return Err(ConflictingEvidence(key, prev, value))
        }
      None => seen[key] = value
    }
  }
  Ok(())
}

///|
/// Parse evidence string in either `Var=State,Var2=State2` format or JSON object format,
/// validating all variable names, state names, and conflicting assignments against `net`.
pub fn parse_evidence(
  net : BayesNet,
  text : String,
) -> Result[Map[String, String], ModelError] {
  let trimmed = trim_ascii(text)
  if trimmed.is_empty() {
    return Ok(Map([]))
  }
  let result : Map[String, String] = Map([])
  let chars = trimmed.to_array()
  if chars[0] == '{' {
    match check_json_evidence_conflicts(trimmed) {
      Ok(_) => ()
      Err(e) => return Err(e)
    }
    let parsed = @json.parse(trimmed[:]) catch {
      _ => return Err(InvalidEvidence("invalid JSON evidence object"))
    }
    guard parsed is Object(fields) else {
      return Err(InvalidEvidence("JSON evidence must be an object"))
    }
    for var_name, val in fields {
      guard val is String(state_name) else {
        return Err(
          InvalidEvidence(
            "JSON evidence value for '" + var_name + "' must be a string",
          ),
        )
      }
      let vid = match net.var_id(var_name) {
        Some(id) => id
        None => return Err(UnknownVariable(var_name))
      }
      if net.state_id(vid, state_name) is None {
        return Err(UnknownState(var_name, state_name))
      }
      result[var_name] = state_name
    }
    return Ok(result)
  }

  let parts = split_char(trimmed, ',')
  for raw_part in parts {
    let part = trim_ascii(raw_part)
    if part.is_empty() {
      return Err(InvalidEvidence("empty evidence assignment entry"))
    }
    let (raw_var, raw_state) = match split_first_eq(part) {
      Some(pair) => pair
      None =>
        return Err(InvalidEvidence("expected 'Var=State', got '" + part + "'"))
    }
    let var_name = trim_ascii(raw_var)
    let state_name = trim_ascii(raw_state)
    if var_name.is_empty() || state_name.is_empty() {
      return Err(InvalidEvidence("empty variable or state in '" + part + "'"))
    }
    let vid = match net.var_id(var_name) {
      Some(id) => id
      None => return Err(UnknownVariable(var_name))
    }
    if net.state_id(vid, state_name) is None {
      return Err(UnknownState(var_name, state_name))
    }
    match result.get(var_name) {
      Some(prev) =>
        if prev != state_name {
          return Err(ConflictingEvidence(var_name, prev, state_name))
        }
      None => result[var_name] = state_name
    }
  }
  Ok(result)
}

///|
/// Validate and resolve a `Map[String, String]` evidence assignment to variable/state integer IDs.
pub fn resolve_evidence(
  net : BayesNet,
  evidence : Map[String, String],
) -> Result[Map[Int32, Int32], ModelError] {
  let resolved : Map[Int32, Int32] = Map([])
  for var_name, state_name in evidence {
    let vid = match net.var_id(var_name) {
      Some(id) => id
      None => return Err(UnknownVariable(var_name))
    }
    let sid = match net.state_id(vid, state_name) {
      Some(id) => id
      None => return Err(UnknownState(var_name, state_name))
    }
    resolved[vid] = sid
  }
  Ok(resolved)
}
