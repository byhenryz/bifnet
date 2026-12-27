///|
pub fn version() -> String {
  "0.1.0"
}

///|
pub fn lex_compare(a : String, b : String) -> Int32 {
  let la = a.length()
  let lb = b.length()
  let min_len = if la < lb { la } else { lb }
  for i = 0; i < min_len; i = i + 1 {
    if a[i] != b[i] {
      return if a[i] < b[i] { -1 } else { 1 }
    }
  }
  if la < lb {
    -1
  } else if la > lb {
    1
  } else {
    0
  }
}

///|
pub fn is_finite(x : Double) -> Bool {
  x - x == 0.0
}

///|
#derive(Eq, Debug)
pub(all) enum ModelError {
  LexError(String)
  ParseError(String)
  DuplicateVariable(String)
  DuplicateState(String, String)
  InvalidStateCount(String, Int32, Int32)
  MissingProbability(String)
  DuplicateProbability(String)
  UnknownVariable(String)
  DuplicateParent(String, String)
  UnknownState(String, String)
  DuplicateParentAssignment(String, String)
  MissingParentAssignment(String, String)
  InvalidProbabilityValue(String, Double)
  RowSumError(String, String, Double)
  CycleDetected(Array[String])
  ConflictingEvidence(String, String, String)
  InvalidEvidence(String)
}

///|
pub fn ModelError::message(self : ModelError) -> String {
  match self {
    LexError(msg) => "lex error: " + msg
    ParseError(msg) => "parse error: " + msg
    DuplicateVariable(name) => "duplicate variable: " + name
    DuplicateState(var_name, state_name) =>
      "duplicate state '" + state_name + "' in variable '" + var_name + "'"
    InvalidStateCount(var_name, declared, actual) =>
      "invalid state count for variable '" +
      var_name +
      "': declared " +
      declared.to_string() +
      ", actual " +
      actual.to_string()
    MissingProbability(var_name) =>
      "missing probability definition for variable '" + var_name + "'"
    DuplicateProbability(var_name) =>
      "duplicate probability definition for variable '" + var_name + "'"
    UnknownVariable(name) => "unknown variable: " + name
    DuplicateParent(child, parent) =>
      "duplicate parent '" + parent + "' in probability of '" + child + "'"
    UnknownState(var_name, state_name) =>
      "unknown state '" + state_name + "' for variable '" + var_name + "'"
    DuplicateParentAssignment(child, assignment) =>
      "duplicate parent assignment " +
      assignment +
      " in probability of '" +
      child +
      "'"
    MissingParentAssignment(child, assignment) =>
      "missing parent assignment " +
      assignment +
      " in probability of '" +
      child +
      "'"
    InvalidProbabilityValue(child, value) =>
      "invalid probability value " +
      value.to_string() +
      " in CPT of '" +
      child +
      "'"
    RowSumError(child, row_label, sum) =>
      "CPT row sum out of tolerance for '" +
      child +
      "' " +
      row_label +
      ": sum=" +
      sum.to_string()
    CycleDetected(path) => "cycle detected in DAG: " + path.join(" -> ")
    ConflictingEvidence(var_name, first, second) =>
      "conflicting evidence for variable '" +
      var_name +
      "': '" +
      first +
      "' vs '" +
      second +
      "'"
    InvalidEvidence(msg) => "invalid evidence: " + msg
  }
}

///|
#derive(Eq, Debug)
pub(all) struct Variable {
  id : Int32
  name : String
  states : Array[String]
  state_index : Map[String, Int32]
}

///|
#derive(Eq, Debug)
pub(all) struct Cpt {
  child : Int32
  parents : Array[Int32]
  /// Row-major over parents (parent 0 slowest .. parent k-1 fastest), child state fastest.
  table : Array[Double]
  max_row_err : Double
}

///|
#derive(Eq, Debug)
pub(all) struct BayesNet {
  name : String
  vars : Array[Variable]
  var_index : Map[String, Int32]
  cpts : Array[Cpt]
  /// Outgoing children per variable, sorted lexicographically by variable name.
  children : Array[Array[Int32]]
  /// Deterministic Kahn topological order (lexicographically smallest variable name first).
  topo_order : Array[Int32]
  edge_count : Int32
  max_in_degree : Int32
  max_cpt_row_error : Double
}

///|
#derive(Eq, Debug)
pub(all) struct RawVariable {
  name : String
  states : Array[String]
}

///|
#derive(Eq, Debug)
pub(all) struct RawCpt {
  child : String
  parents : Array[String]
  table : Array[Double]
}

///|
pub fn BayesNet::num_vars(self : BayesNet) -> Int32 {
  self.vars.length()
}

///|
pub fn BayesNet::var_id(self : BayesNet, name : String) -> Int32? {
  self.var_index.get(name)
}

///|
pub fn BayesNet::state_id(
  self : BayesNet,
  var_id : Int32,
  state_name : String,
) -> Int32? {
  if var_id < 0 || var_id >= self.vars.length() {
    return None
  }
  self.vars[var_id].state_index.get(state_name)
}

///|
pub fn BayesNet::topo_names(self : BayesNet) -> Array[String] {
  self.topo_order.map(id => self.vars[id].name)
}

///|
pub fn BayesNet::cpt_prob(
  self : BayesNet,
  child : Int32,
  assignment : Array[Int32],
) -> Double {
  let cpt = self.cpts[child]
  let mut row_idx = 0
  for p in cpt.parents {
    row_idx = row_idx * self.vars[p].states.length() + assignment[p]
  }
  let child_card = self.vars[child].states.length()
  cpt.table[row_idx * child_card + assignment[child]]
}

///|
pub fn format_parent_tuple(
  vars : Array[Variable],
  parents : Array[Int32],
  row_idx : Int32,
) -> String {
  if parents.is_empty() {
    return "(prior)"
  }
  let k = parents.length()
  let names : Array[String] = Array::make(k, "")
  let mut rem = row_idx
  for i = k - 1; i >= 0; i = i - 1 {
    let p_var = vars[parents[i]]
    let card = p_var.states.length()
    let s = rem % card
    rem = rem / card
    names[i] = p_var.states[s]
  }
  "(" + names.join(", ") + ")"
}

///|
fn checked_parent_combos(
  vars : Array[Variable],
  parents : Array[Int32],
  child_name : String,
) -> Result[Int32, ModelError] {
  let limit = 100_000_000
  let mut total = 1
  for p in parents {
    let card = vars[p].states.length()
    if total > limit / card {
      return Err(
        ParseError(
          "CPT parent state space too large for variable '" + child_name + "'",
        ),
      )
    }
    total = total * card
  }
  Ok(total)
}

///|
pub fn BayesNet::from_parts(
  name : String,
  raw_vars : Array[RawVariable],
  raw_cpts : Array[RawCpt],
) -> Result[BayesNet, ModelError] {
  if raw_vars.is_empty() {
    return Err(
      ParseError("Bayesian network must declare at least one variable"),
    )
  }
  let vars : Array[Variable] = []
  let var_index : Map[String, Int32] = Map([])
  for i, rv in raw_vars {
    if rv.name.is_empty() {
      return Err(ParseError("variable name cannot be empty"))
    }
    if var_index.contains(rv.name) {
      return Err(DuplicateVariable(rv.name))
    }
    if rv.states.length() < 2 {
      return Err(
        InvalidStateCount(rv.name, rv.states.length(), rv.states.length()),
      )
    }
    let state_index : Map[String, Int32] = Map([])
    for s_idx, s_name in rv.states {
      if s_name.is_empty() {
        return Err(ParseError("empty state name in variable '" + rv.name + "'"))
      }
      if state_index.contains(s_name) {
        return Err(DuplicateState(rv.name, s_name))
      }
      state_index[s_name] = s_idx
    }
    var_index[rv.name] = i
    vars.push({ id: i, name: rv.name, states: rv.states.copy(), state_index, })
  }

  let n = vars.length()
  let cpt_slots : Array[Cpt?] = Array::make(n, None)
  let mut max_cpt_row_error = 0.0
  let mut edge_count = 0
  let mut max_in_degree = 0

  for rc in raw_cpts {
    let child_id = match var_index.get(rc.child) {
      Some(id) => id
      None => return Err(UnknownVariable(rc.child))
    }
    if cpt_slots[child_id] is Some(_) {
      return Err(DuplicateProbability(rc.child))
    }
    let parent_ids : Array[Int32] = []
    let seen_parents : Map[Int32, Bool] = Map([])
    for p_name in rc.parents {
      let p_id = match var_index.get(p_name) {
        Some(id) => id
        None => return Err(UnknownVariable(p_name))
      }
      if seen_parents.contains(p_id) {
        return Err(DuplicateParent(rc.child, p_name))
      }
      seen_parents[p_id] = true
      parent_ids.push(p_id)
    }
    let num_combos = match checked_parent_combos(vars, parent_ids, rc.child) {
      Ok(c) => c
      Err(e) => return Err(e)
    }
    let child_card = vars[child_id].states.length()
    let expected_len = num_combos * child_card
    if rc.table.length() != expected_len {
      return Err(
        ParseError(
          "CPT table length mismatch for '" +
          rc.child +
          "': expected " +
          expected_len.to_string() +
          ", got " +
          rc.table.length().to_string(),
        ),
      )
    }

    let table : Array[Double] = Array::make(expected_len, 0.0)
    let mut cpt_max_err = 0.0
    for row = 0; row < num_combos; row = row + 1 {
      let base = row * child_card
      let mut row_sum = 0.0
      for s = 0; s < child_card; s = s + 1 {
        let p = rc.table[base + s]
        if !is_finite(p) || p < 0.0 || p > 1.0 {
          return Err(InvalidProbabilityValue(rc.child, p))
        }
        // Preserve raw value without renormalization; canonicalize -0.0 to 0.0.
        let clean = if p == 0.0 { 0.0 } else { p }
        table[base + s] = clean
        row_sum = row_sum + clean
      }
      let diff = (row_sum - 1.0).abs()
      if diff > 1.0e-6 {
        let label = format_parent_tuple(vars, parent_ids, row)
        return Err(RowSumError(rc.child, label, row_sum))
      }
      if diff > cpt_max_err {
        cpt_max_err = diff
      }
    }
    if cpt_max_err > max_cpt_row_error {
      max_cpt_row_error = cpt_max_err
    }
    edge_count = edge_count + parent_ids.length()
    if parent_ids.length() > max_in_degree {
      max_in_degree = parent_ids.length()
    }
    cpt_slots[child_id] = Some({
      child: child_id,
      parents: parent_ids,
      table,
      max_row_err: cpt_max_err,
    })
  }

  let cpts : Array[Cpt] = []
  for i = 0; i < n; i = i + 1 {
    match cpt_slots[i] {
      Some(c) => cpts.push(c)
      None => return Err(MissingProbability(vars[i].name))
    }
  }

  // Build deterministic adjacency lists (children sorted by variable name ascending).
  let children : Array[Array[Int32]] = Array::makei(n, _ => [])
  for child_id = 0; child_id < n; child_id = child_id + 1 {
    for p_id in cpts[child_id].parents {
      children[p_id].push(child_id)
    }
  }
  for u = 0; u < n; u = u + 1 {
    children[u].sort_by((a, b) => lex_compare(vars[a].name, vars[b].name))
  }

  // Detect self-loops and directed cycles deterministically (reporting concrete cycle path).
  match detect_cycle(vars, children) {
    Some(cycle_path) => return Err(CycleDetected(cycle_path))
    None => ()
  }

  // Compute deterministic Kahn topological order (lexicographically smallest variable name first).
  let topo_order = kahn_topo_order(vars, cpts, children)

  Ok({
    name,
    vars,
    var_index,
    cpts,
    children,
    topo_order,
    edge_count,
    max_in_degree,
    max_cpt_row_error,
  })
}

///|
fn detect_cycle(
  vars : Array[Variable],
  children : Array[Array[Int32]],
) -> Array[String]? {
  let n = vars.length()
  let order : Array[Int32] = Array::makei(n, i => i)
  order.sort_by((a, b) => lex_compare(vars[a].name, vars[b].name))
  // 0 = unvisited, 1 = on stack, 2 = done
  let color : Array[Int32] = Array::make(n, 0)
  let stack : Array[Int32] = []
  let stack_pos : Array[Int32] = Array::make(n, -1)

  fn dfs(u : Int32) -> Array[String]? {
    color[u] = 1
    stack_pos[u] = stack.length()
    stack.push(u)
    for v in children[u] {
      if color[v] == 1 {
        let path : Array[String] = []
        let start = stack_pos[v]
        for k = start; k < stack.length(); k = k + 1 {
          path.push(vars[stack[k]].name)
        }
        path.push(vars[v].name)
        return Some(path)
      } else if color[v] == 0 {
        match dfs(v) {
          Some(cycle) => return Some(cycle)
          None => ()
        }
      }
    }
    stack.pop() |> ignore
    stack_pos[u] = -1
    color[u] = 2
    None
  }

  for u in order {
    if color[u] == 0 {
      match dfs(u) {
        Some(cycle) => return Some(cycle)
        None => ()
      }
    }
  }
  None
}

///|
fn kahn_topo_order(
  vars : Array[Variable],
  cpts : Array[Cpt],
  children : Array[Array[Int32]],
) -> Array[Int32] {
  let n = vars.length()
  let in_deg : Array[Int32] = Array::makei(n, i => cpts[i].parents.length())
  let ready : Array[Int32] = []
  for i = 0; i < n; i = i + 1 {
    if in_deg[i] == 0 {
      ready.push(i)
    }
  }
  let order : Array[Int32] = []
  while !ready.is_empty() {
    let mut best_idx = 0
    for i = 1; i < ready.length(); i = i + 1 {
      if lex_compare(vars[ready[i]].name, vars[ready[best_idx]].name) < 0 {
        best_idx = i
      }
    }
    let u = ready.remove(best_idx)
    order.push(u)
    for v in children[u] {
      in_deg[v] = in_deg[v] - 1
      if in_deg[v] == 0 {
        ready.push(v)
      }
    }
  }
  order
}
