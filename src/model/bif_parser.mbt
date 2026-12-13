///|
priv struct Parser {
  tokens : Array[Token]
  mut pos : Int
}

///|
fn Parser::peek(self : Parser) -> Token {
  self.tokens[self.pos]
}

///|
fn Parser::advance(self : Parser) -> Token {
  let tok = self.tokens[self.pos]
  if self.pos + 1 < self.tokens.length() {
    self.pos = self.pos + 1
  }
  tok
}

///|
fn tok_loc(tok : Token) -> String {
  "line " + tok.line.to_string() + ", col " + tok.col.to_string()
}

///|
fn Parser::expect_kind(
  self : Parser,
  expected : TokenKind,
  label : String,
) -> Result[Unit, ModelError] {
  let tok = self.advance()
  if tok.kind == expected {
    Ok(())
  } else {
    Err(ParseError("expected " + label + " at " + tok_loc(tok)))
  }
}

///|
fn Parser::expect_name(
  self : Parser,
  label : String,
) -> Result[String, ModelError] {
  let tok = self.advance()
  match tok.kind {
    Atom(s) | Quoted(s) =>
      if s.is_empty() {
        Err(ParseError("empty " + label + " at " + tok_loc(tok)))
      } else {
        Ok(s)
      }
    _ => Err(ParseError("expected " + label + " at " + tok_loc(tok)))
  }
}

///|
fn Parser::expect_keyword(
  self : Parser,
  kw : String,
) -> Result[Unit, ModelError] {
  let tok = self.advance()
  match tok.kind {
    Atom(s) if s == kw => Ok(())
    _ => Err(ParseError("expected '" + kw + "' at " + tok_loc(tok)))
  }
}

///|
fn Parser::skip_braced_block(self : Parser) -> Result[Unit, ModelError] {
  match self.expect_kind(LBrace, "'{'") {
    Ok(_) => ()
    Err(e) => return Err(e)
  }
  let mut depth = 1
  while depth > 0 {
    let tok = self.advance()
    match tok.kind {
      LBrace => depth = depth + 1
      RBrace => depth = depth - 1
      Eof =>
        return Err(ParseError("unterminated '{' block at " + tok_loc(tok)))
      _ => ()
    }
  }
  Ok(())
}

///|
fn Parser::skip_property_stmt(self : Parser) -> Result[Unit, ModelError] {
  let mut brace_depth = 0
  let mut paren_depth = 0
  let mut bracket_depth = 0
  while true {
    let tok = self.advance()
    match tok.kind {
      LBrace => brace_depth = brace_depth + 1
      RBrace => {
        if brace_depth == 0 {
          return Err(
            ParseError("unexpected '}' in property at " + tok_loc(tok)),
          )
        }
        brace_depth = brace_depth - 1
      }
      LParen => paren_depth = paren_depth + 1
      RParen => if paren_depth > 0 { paren_depth = paren_depth - 1 }
      LBracket => bracket_depth = bracket_depth + 1
      RBracket => if bracket_depth > 0 { bracket_depth = bracket_depth - 1 }
      Semicolon if brace_depth == 0 && paren_depth == 0 && bracket_depth == 0 =>
        return Ok(())
      Eof =>
        return Err(
          ParseError("unterminated property statement at " + tok_loc(tok)),
        )
      _ => ()
    }
  }
  Ok(())
}

///|
fn parse_nonneg_int(s : String) -> Int? {
  if s.is_empty() {
    return None
  }
  let chars = s.to_array()
  let mut acc = 0
  for ch in chars {
    if ch < '0' || ch > '9' {
      return None
    }
    let d = ch.to_int() - '0'.to_int()
    if acc > (2147483647 - d) / 10 {
      return None
    }
    acc = acc * 10 + d
  }
  Some(acc)
}

///|
fn ascii_lower(s : String) -> String {
  let buf = StringBuilder::new()
  for ch in s {
    if ch >= 'A' && ch <= 'Z' {
      buf.write_char(Int::unsafe_to_char(ch.to_int() + 32))
    } else {
      buf.write_char(ch)
    }
  }
  buf.to_string()
}

///|
fn parse_prob_token(child : String, tok : Token) -> Result[Double, ModelError] {
  match tok.kind {
    Atom(s) => {
      let lower = ascii_lower(s)
      if lower == "nan" || lower == "+nan" || lower == "-nan" {
        return Err(InvalidProbabilityValue(child, 0.0 / 0.0))
      }
      if lower == "inf" ||
        lower == "+inf" ||
        lower == "infinity" ||
        lower == "+infinity" {
        return Err(InvalidProbabilityValue(child, 1.0 / 0.0))
      }
      if lower == "-inf" || lower == "-infinity" {
        return Err(InvalidProbabilityValue(child, -1.0 / 0.0))
      }
      let value = @string.parse_double(s[:]) catch {
        _ =>
          return Err(
            ParseError(
              "expected probability number, got '" +
              s +
              "' at " +
              tok_loc(tok),
            ),
          )
      }
      if !is_finite(value) || value < 0.0 || value > 1.0 {
        return Err(InvalidProbabilityValue(child, value))
      }
      Ok(value)
    }
    _ => Err(ParseError("expected probability number at " + tok_loc(tok)))
  }
}

///|
priv enum ParsedProbBody {
  TableBody(Array[Double])
  RowsBody(Array[(Array[String], Array[Double])])
}

///|
priv struct ParsedProb {
  child : String
  parents : Array[String]
  body : ParsedProbBody
}

///|
fn Parser::parse_prob_values(
  self : Parser,
  child : String,
) -> Result[Array[Double], ModelError] {
  let values : Array[Double] = []
  while true {
    let tok = self.peek()
    match tok.kind {
      Semicolon => {
        self.advance() |> ignore
        break
      }
      Eof | RBrace =>
        return Err(
          ParseError(
            "expected ';' at end of probability values at " + tok_loc(tok),
          ),
        )
      _ => {
        let num_tok = self.advance()
        match parse_prob_token(child, num_tok) {
          Ok(v) => values.push(v)
          Err(e) => return Err(e)
        }
        if self.peek().kind == Comma {
          self.advance() |> ignore
          if self.peek().kind == Semicolon {
            return Err(
              ParseError(
                "trailing comma before ';' in probability list at " +
                tok_loc(self.peek()),
              ),
            )
          }
        }
      }
    }
  }
  if values.is_empty() {
    return Err(
      ParseError("empty probability list for variable '" + child + "'"),
    )
  }
  Ok(values)
}

///|
fn Parser::parse_variable_block(self : Parser) -> Result[RawVariable, ModelError] {
  let name = match self.expect_name("variable name") {
    Ok(n) => n
    Err(e) => return Err(e)
  }
  match self.expect_kind(LBrace, "'{'") {
    Ok(_) => ()
    Err(e) => return Err(e)
  }
  let mut found_type = false
  let mut declared_k = 0
  let states : Array[String] = []

  while true {
    let tok = self.peek()
    match tok.kind {
      RBrace => {
        self.advance() |> ignore
        break
      }
      Atom("property") => {
        self.advance() |> ignore
        match self.skip_property_stmt() {
          Ok(_) => ()
          Err(e) => return Err(e)
        }
      }
      Atom("type") => {
        if found_type {
          return Err(
            ParseError(
              "duplicate 'type' declaration in variable '" +
              name +
              "' at " +
              tok_loc(tok),
            ),
          )
        }
        found_type = true
        self.advance() |> ignore
        match self.expect_keyword("discrete") {
          Ok(_) => ()
          Err(e) => return Err(e)
        }
        match self.expect_kind(LBracket, "'['") {
          Ok(_) => ()
          Err(e) => return Err(e)
        }
        let k_tok = self.advance()
        declared_k = match k_tok.kind {
          Atom(s) =>
            match parse_nonneg_int(s) {
              Some(k) => k
              None =>
                return Err(
                  ParseError(
                    "expected non-negative integer state count at " +
                    tok_loc(k_tok),
                  ),
                )
            }
          _ =>
            return Err(
              ParseError("expected integer state count at " + tok_loc(k_tok)),
            )
        }
        match self.expect_kind(RBracket, "']'") {
          Ok(_) => ()
          Err(e) => return Err(e)
        }
        match self.expect_kind(LBrace, "'{'") {
          Ok(_) => ()
          Err(e) => return Err(e)
        }
        while self.peek().kind != RBrace {
          let state_name = match self.expect_name("state name") {
            Ok(s) => s
            Err(e) => return Err(e)
          }
          states.push(state_name)
          if self.peek().kind == Comma {
            self.advance() |> ignore
            if self.peek().kind == RBrace {
              return Err(
                ParseError(
                  "trailing comma in state list of '" +
                  name +
                  "' at " +
                  tok_loc(self.peek()),
                ),
              )
            }
          } else if self.peek().kind != RBrace {
            // Standard BIF also permits whitespace-separated states; continue loop
            ()
          }
        }
        match self.expect_kind(RBrace, "'}'") {
          Ok(_) => ()
          Err(e) => return Err(e)
        }
        match self.expect_kind(Semicolon, "';'") {
          Ok(_) => ()
          Err(e) => return Err(e)
        }
      }
      Eof =>
        return Err(
          ParseError(
            "unterminated variable block '" + name + "' at " + tok_loc(tok),
          ),
        )
      _ =>
        return Err(
          ParseError(
            "unexpected token inside variable block '" +
            name +
            "' at " +
            tok_loc(tok),
          ),
        )
    }
  }

  if !found_type {
    return Err(ParseError("missing 'type discrete' in variable '" + name + "'"))
  }
  if declared_k < 2 || states.length() != declared_k {
    return Err(InvalidStateCount(name, declared_k, states.length()))
  }
  Ok({ name, states })
}

///|
fn Parser::parse_probability_block(
  self : Parser,
) -> Result[ParsedProb, ModelError] {
  match self.expect_kind(LParen, "'('") {
    Ok(_) => ()
    Err(e) => return Err(e)
  }
  let child = match self.expect_name("child variable name") {
    Ok(n) => n
    Err(e) => return Err(e)
  }
  let parents : Array[String] = []
  if self.peek().kind == Pipe {
    self.advance() |> ignore
    if self.peek().kind == RParen {
      return Err(
        ParseError(
          "expected at least one parent after '|' for '" +
          child +
          "' at " +
          tok_loc(self.peek()),
        ),
      )
    }
    while self.peek().kind != RParen {
      let p = match self.expect_name("parent variable name") {
        Ok(n) => n
        Err(e) => return Err(e)
      }
      parents.push(p)
      if self.peek().kind == Comma {
        self.advance() |> ignore
        if self.peek().kind == RParen {
          return Err(
            ParseError(
              "trailing comma in parent list of '" +
              child +
              "' at " +
              tok_loc(self.peek()),
            ),
          )
        }
      }
    }
  }
  match self.expect_kind(RParen, "')'") {
    Ok(_) => ()
    Err(e) => return Err(e)
  }
  match self.expect_kind(LBrace, "'{'") {
    Ok(_) => ()
    Err(e) => return Err(e)
  }

  let mut table_vals : Array[Double]? = None
  let rows : Array[(Array[String], Array[Double])] = []

  while true {
    let tok = self.peek()
    match tok.kind {
      RBrace => {
        self.advance() |> ignore
        break
      }
      Atom("property") => {
        self.advance() |> ignore
        match self.skip_property_stmt() {
          Ok(_) => ()
          Err(e) => return Err(e)
        }
      }
      Atom("table") => {
        if table_vals is Some(_) || !rows.is_empty() {
          return Err(
            ParseError(
              "duplicate or mixed 'table' in probability of '" +
              child +
              "' at " +
              tok_loc(tok),
            ),
          )
        }
        self.advance() |> ignore
        let vals = match self.parse_prob_values(child) {
          Ok(v) => v
          Err(e) => return Err(e)
        }
        table_vals = Some(vals)
      }
      LParen => {
        if table_vals is Some(_) {
          return Err(
            ParseError(
              "cannot mix 'table' and row assignments in probability of '" +
              child +
              "' at " +
              tok_loc(tok),
            ),
          )
        }
        if parents.is_empty() {
          return Err(
            ParseError(
              "parent tuple assignment is invalid for root variable '" +
              child +
              "' at " +
              tok_loc(tok),
            ),
          )
        }
        self.advance() |> ignore
        let tuple : Array[String] = []
        while self.peek().kind != RParen {
          let st = match self.expect_name("parent state name") {
            Ok(s) => s
            Err(e) => return Err(e)
          }
          tuple.push(st)
          if self.peek().kind == Comma {
            self.advance() |> ignore
            if self.peek().kind == RParen {
              return Err(
                ParseError(
                  "trailing comma in parent state tuple of '" +
                  child +
                  "' at " +
                  tok_loc(self.peek()),
                ),
              )
            }
          }
        }
        match self.expect_kind(RParen, "')'") {
          Ok(_) => ()
          Err(e) => return Err(e)
        }
        if tuple.length() != parents.length() {
          return Err(
            ParseError(
              "parent tuple arity mismatch in '" +
              child +
              "': expected " +
              parents.length().to_string() +
              ", got " +
              tuple.length().to_string(),
            ),
          )
        }
        let vals = match self.parse_prob_values(child) {
          Ok(v) => v
          Err(e) => return Err(e)
        }
        rows.push((tuple, vals))
      }
      Eof =>
        return Err(
          ParseError(
            "unterminated probability block for '" +
            child +
            "' at " +
            tok_loc(tok),
          ),
        )
      _ =>
        return Err(
          ParseError(
            "unexpected token inside probability block for '" +
            child +
            "' at " +
            tok_loc(tok),
          ),
        )
    }
  }

  let body = match table_vals {
    Some(vals) => TableBody(vals)
    None =>
      if rows.is_empty() {
        return Err(
          ParseError("empty probability block for variable '" + child + "'"),
        )
      } else {
        RowsBody(rows)
      }
  }
  Ok({ child, parents, body })
}

///|
pub fn parse_bif(input : String) -> Result[BayesNet, ModelError] {
  let tokens = match lex_bif(input) {
    Ok(t) => t
    Err(e) => return Err(e)
  }
  let parser : Parser = { tokens, pos: 0 }
  let mut net_name = "unknown"
  let mut seen_network = false
  let raw_vars : Array[RawVariable] = []
  let parsed_probs : Array[ParsedProb] = []

  while parser.peek().kind != Eof {
    let tok = parser.advance()
    match tok.kind {
      Atom("network") => {
        if seen_network {
          return Err(
            ParseError("duplicate 'network' block at " + tok_loc(tok)),
          )
        }
        seen_network = true
        net_name = match parser.expect_name("network name") {
          Ok(n) => n
          Err(e) => return Err(e)
        }
        match parser.skip_braced_block() {
          Ok(_) => ()
          Err(e) => return Err(e)
        }
      }
      Atom("variable") => {
        let rv = match parser.parse_variable_block() {
          Ok(v) => v
          Err(e) => return Err(e)
        }
        raw_vars.push(rv)
      }
      Atom("probability") => {
        let rp = match parser.parse_probability_block() {
          Ok(p) => p
          Err(e) => return Err(e)
        }
        parsed_probs.push(rp)
      }
      _ =>
        return Err(
          ParseError(
            "unexpected top-level token at " + tok_loc(tok),
          ),
        )
    }
  }

  if raw_vars.is_empty() {
    return Err(ParseError("no variables declared in .bif input"))
  }

  // First build variable lookup table to assemble row-major CPT tables with strict row checks.
  let vars : Array[Variable] = []
  let var_index : Map[String, Int] = Map([])
  for i, rv in raw_vars {
    if var_index.contains(rv.name) {
      return Err(DuplicateVariable(rv.name))
    }
    let state_index : Map[String, Int] = Map([])
    for s_idx, s_name in rv.states {
      if state_index.contains(s_name) {
        return Err(DuplicateState(rv.name, s_name))
      }
      state_index[s_name] = s_idx
    }
    var_index[rv.name] = i
    vars.push({ id: i, name: rv.name, states: rv.states, state_index })
  }

  let raw_cpts : Array[RawCpt] = []
  let seen_prob_var : Map[Int, Bool] = Map([])
  for pp in parsed_probs {
    let child_id = match var_index.get(pp.child) {
      Some(id) => id
      None => return Err(UnknownVariable(pp.child))
    }
    if seen_prob_var.contains(child_id) {
      return Err(DuplicateProbability(pp.child))
    }
    seen_prob_var[child_id] = true

    let parent_ids : Array[Int] = []
    let seen_parents : Map[Int, Bool] = Map([])
    for p_name in pp.parents {
      let p_id = match var_index.get(p_name) {
        Some(id) => id
        None => return Err(UnknownVariable(p_name))
      }
      if seen_parents.contains(p_id) {
        return Err(DuplicateParent(pp.child, p_name))
      }
      seen_parents[p_id] = true
      parent_ids.push(p_id)
    }

    let num_combos = match checked_parent_combos(vars, parent_ids, pp.child) {
      Ok(c) => c
      Err(e) => return Err(e)
    }
    let child_card = vars[child_id].states.length()
    let expected_len = num_combos * child_card

    let table : Array[Double] = match pp.body {
      TableBody(vals) => {
        if vals.length() != expected_len {
          return Err(
            ParseError(
              "table length mismatch for '" +
              pp.child +
              "': expected " +
              expected_len.to_string() +
              ", got " +
              vals.length().to_string(),
            ),
          )
        }
        vals
      }
      RowsBody(rows) => {
        let assembled : Array[Double] = Array::make(expected_len, 0.0)
        let seen_rows : Array[Bool] = Array::make(num_combos, false)
        for row_entry in rows {
          let (tuple, vals) = row_entry
          if vals.length() != child_card {
            return Err(
              ParseError(
                "row probability count mismatch for '" +
                pp.child +
                "': expected " +
                child_card.to_string() +
                ", got " +
                vals.length().to_string(),
              ),
            )
          }
          let mut row_idx = 0
          for i = 0; i < parent_ids.length(); i = i + 1 {
            let p_var = vars[parent_ids[i]]
            let st_idx = match p_var.state_index.get(tuple[i]) {
              Some(idx) => idx
              None => return Err(UnknownState(p_var.name, tuple[i]))
            }
            row_idx = row_idx * p_var.states.length() + st_idx
          }
          if seen_rows[row_idx] {
            let label = "(" + tuple.join(", ") + ")"
            return Err(DuplicateParentAssignment(pp.child, label))
          }
          seen_rows[row_idx] = true
          let base = row_idx * child_card
          for j = 0; j < child_card; j = j + 1 {
            assembled[base + j] = vals[j]
          }
        }
        for row_idx = 0; row_idx < num_combos; row_idx = row_idx + 1 {
          if !seen_rows[row_idx] {
            let label = format_parent_tuple(vars, parent_ids, row_idx)
            return Err(MissingParentAssignment(pp.child, label))
          }
        }
        assembled
      }
    }

    raw_cpts.push({ child: pp.child, parents: pp.parents, table })
  }

  BayesNet::from_parts(net_name, raw_vars, raw_cpts)
}

///|
fn needs_bif_quoting(s : String) -> Bool {
  if s.is_empty() {
    return true
  }
  let chars = s.to_array()
  for i, ch in chars {
    if is_ws(ch) || is_delim(ch) {
      return true
    }
    if ch == '/' &&
      i + 1 < chars.length() &&
      (chars[i + 1] == '/' || chars[i + 1] == '*') {
      return true
    }
  }
  if s == "network" ||
    s == "variable" ||
    s == "probability" ||
    s == "type" ||
    s == "discrete" ||
    s == "table" ||
    s == "property" {
    return true
  }
  false
}

///|
fn format_bif_ident(s : String) -> String {
  if !needs_bif_quoting(s) {
    return s
  }
  let buf = StringBuilder::new()
  buf.write_char('"')
  for ch in s {
    if ch == '"' {
      buf.write_string("\\\"")
    } else if ch == '\\' {
      buf.write_string("\\\\")
    } else if ch == '\n' {
      buf.write_string("\\n")
    } else if ch == '\r' {
      buf.write_string("\\r")
    } else if ch == '\t' {
      buf.write_string("\\t")
    } else {
      buf.write_char(ch)
    }
  }
  buf.write_char('"')
  buf.to_string()
}

///|
pub fn format_bif(net : BayesNet) -> String {
  let buf = StringBuilder::new()
  buf.write_string("network ")
  buf.write_string(format_bif_ident(net.name))
  buf.write_string(" {\n}\n")
  for v in net.vars {
    buf.write_string("variable ")
    buf.write_string(format_bif_ident(v.name))
    buf.write_string(" {\n  type discrete [ ")
    buf.write_string(v.states.length().to_string())
    buf.write_string(" ] { ")
    for i, s in v.states {
      if i > 0 {
        buf.write_string(", ")
      }
      buf.write_string(format_bif_ident(s))
    }
    buf.write_string(" };\n}\n")
  }
  for cpt in net.cpts {
    let child_var = net.vars[cpt.child]
    let child_card = child_var.states.length()
    buf.write_string("probability ( ")
    buf.write_string(format_bif_ident(child_var.name))
    if !cpt.parents.is_empty() {
      buf.write_string(" | ")
      for i, p_id in cpt.parents {
        if i > 0 {
          buf.write_string(", ")
        }
        buf.write_string(format_bif_ident(net.vars[p_id].name))
      }
    }
    buf.write_string(" ) {\n")
    if cpt.parents.is_empty() {
      buf.write_string("  table ")
      for j = 0; j < child_card; j = j + 1 {
        if j > 0 {
          buf.write_string(", ")
        }
        buf.write_string(cpt.table[j].to_string())
      }
      buf.write_string(";\n")
    } else {
      let num_combos = cpt.table.length() / child_card
      let k = cpt.parents.length()
      for row = 0; row < num_combos; row = row + 1 {
        let names : Array[String] = Array::make(k, "")
        let mut rem = row
        for i = k - 1; i >= 0; i = i - 1 {
          let p_var = net.vars[cpt.parents[i]]
          let card = p_var.states.length()
          let s = rem % card
          rem = rem / card
          names[i] = format_bif_ident(p_var.states[s])
        }
        buf.write_string("  (")
        buf.write_string(names.join(", "))
        buf.write_string(") ")
        let base = row * child_card
        for j = 0; j < child_card; j = j + 1 {
          if j > 0 {
            buf.write_string(", ")
          }
          buf.write_string(cpt.table[base + j].to_string())
        }
        buf.write_string(";\n")
      }
    }
    buf.write_string("}\n")
  }
  buf.to_string()
}
