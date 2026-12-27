///|
fn build_interaction_graph(
  n : Int32,
  factors : Array[Factor],
) -> Array[Array[Bool]] {
  let adj : Array[Array[Bool]] = Array::makei(n, _ => Array::make(n, false))
  for f in factors {
    for i = 0; i < f.vars.length(); i = i + 1 {
      for j = i + 1; j < f.vars.length(); j = j + 1 {
        let a = f.vars[i]
        let b = f.vars[j]
        adj[a][b] = true
        adj[b][a] = true
      }
    }
  }
  adj
}

///|
fn multiply_factor_list(
  net : @model.BayesNet,
  factors : Array[Factor],
  max_table : Int32,
) -> Result[Factor, InferError] {
  if factors.is_empty() {
    return factor_ones(net, [], max_table)
  }
  let ordered = factors.copy()
  ordered.sort_by((a, b) => {
    if a.values.length() != b.values.length() {
      a.values.length() - b.values.length()
    } else if a.vars.length() != b.vars.length() {
      a.vars.length() - b.vars.length()
    } else {
      let min_len = a.vars.length()
      for i = 0; i < min_len; i = i + 1 {
        if a.vars[i] != b.vars[i] {
          return a.vars[i] - b.vars[i]
        }
      }
      0
    }
  })
  let mut acc = ordered[0]
  for i = 1; i < ordered.length(); i = i + 1 {
    acc = match factor_multiply(net, acc, ordered[i], max_table) {
      Ok(f) => f
      Err(e) => return Err(e)
    }
  }
  Ok(acc)
}

///|
fn ve_eliminate(
  net : @model.BayesNet,
  initial_factors : Array[Factor],
  elim_vars : Array[Int32],
  max_table : Int32,
) -> Result[Factor, InferError] {
  let n = net.num_vars()
  let names = net.vars.map(v => v.name)
  let adj = build_interaction_graph(n, initial_factors)
  let (elim_order, _) = @graph.min_fill_eliminate(names, adj, elim_vars)

  let mut pool = initial_factors.copy()
  for v in elim_order {
    let with_v : Array[Factor] = []
    let without_v : Array[Factor] = []
    for f in pool {
      if factor_contains_var(f, v) {
        with_v.push(f)
      } else {
        without_v.push(f)
      }
    }
    if !with_v.is_empty() {
      let prod = match multiply_factor_list(net, with_v, max_table) {
        Ok(p) => p
        Err(e) => return Err(e)
      }
      let summed = factor_sum_out_var(net, prod, v)
      if summed.is_zero {
        return Err(
          ImpossibleEvidence(
            "zero factor encountered while eliminating '" +
            net.vars[v].name +
            "'",
          ),
        )
      }
      without_v.push(summed)
      pool = without_v
    }
  }

  let final_factor = match multiply_factor_list(net, pool, max_table) {
    Ok(f) => f
    Err(e) => return Err(e)
  }
  if final_factor.is_zero {
    return Err(ImpossibleEvidence("evidence has zero probability"))
  }
  Ok(final_factor)
}

///|
fn sliced_factors_for_evidence(
  net : @model.BayesNet,
  ev_map : Map[Int32, Int32],
  max_table : Int32,
) -> Result[Array[Factor], InferError] {
  let n = net.num_vars()
  let factors : Array[Factor] = []
  for i = 0; i < n; i = i + 1 {
    let f = match factor_from_cpt(net, i, ev_map, true, max_table) {
      Ok(fac) => fac
      Err(e) => return Err(e)
    }
    if f.is_zero {
      return Err(
        ImpossibleEvidence(
          "evidence directly contradicts CPT of '" + net.vars[i].name + "'",
        ),
      )
    }
    factors.push(f)
  }
  Ok(factors)
}

///|
fn component_factors_for_var(
  n : Int32,
  factors : Array[Factor],
  target : Int32,
) -> (Array[Factor], Array[Int32]) {
  let adj = build_interaction_graph(n, factors)
  let visited : Array[Bool] = Array::make(n, false)
  let queue : Array[Int32] = [target]
  visited[target] = true
  let mut head = 0
  while head < queue.length() {
    let u = queue[head]
    head = head + 1
    for v = 0; v < n; v = v + 1 {
      if adj[u][v] && !visited[v] {
        visited[v] = true
        queue.push(v)
      }
    }
  }
  let comp_factors : Array[Factor] = []
  for f in factors {
    if !f.vars.is_empty() && visited[f.vars[0]] {
      comp_factors.push(f)
    }
  }
  let elim_vars : Array[Int32] = []
  for v in queue {
    if v != target {
      elim_vars.push(v)
    }
  }
  (comp_factors, elim_vars)
}

///|
pub fn compute_log_evidence_ve(
  net : @model.BayesNet,
  ev_map : Map[Int32, Int32],
  max_table : Int32,
) -> Result[Double, InferError] {
  let factors = match sliced_factors_for_evidence(net, ev_map, max_table) {
    Ok(fs) => fs
    Err(e) => return Err(e)
  }
  let n = net.num_vars()
  let elim_all : Array[Int32] = []
  for i = 0; i < n; i = i + 1 {
    if !ev_map.contains(i) {
      elim_all.push(i)
    }
  }
  let scalar = match ve_eliminate(net, factors, elim_all, max_table) {
    Ok(f) => f
    Err(e) => return Err(e)
  }
  match factor_scalar_log(scalar) {
    Some(lv) => Ok(lv)
    None => Err(ImpossibleEvidence("evidence has zero probability"))
  }
}

///|
/// Exact posterior marginals `P(Q | E)` and evidence probability `P(E)` via
/// Min-Fill Variable Elimination with log-scale underflow protection.
pub fn infer_ve(
  net : @model.BayesNet,
  queries : Array[String],
  evidence : Map[String, String],
  max_table~ : Int32 = default_max_table_size,
) -> Result[InferReport, InferError] {
  if max_table < 1 {
    return Err(InvalidLimit(max_table))
  }
  let ev_map = match @model.resolve_evidence(net, evidence) {
    Ok(m) => m
    Err(e) => return Err(ModelErr(e))
  }
  let query_ids = match resolve_query_ids(net, queries) {
    Ok(qs) => qs
    Err(e) => return Err(e)
  }
  let factors = match sliced_factors_for_evidence(net, ev_map, max_table) {
    Ok(fs) => fs
    Err(e) => return Err(e)
  }
  let n = net.num_vars()
  let all_unobserved : Array[Int32] = []
  for i = 0; i < n; i = i + 1 {
    if !ev_map.contains(i) {
      all_unobserved.push(i)
    }
  }
  let scalar = match ve_eliminate(net, factors, all_unobserved, max_table) {
    Ok(f) => f
    Err(e) => return Err(e)
  }
  let log_evidence = match factor_scalar_log(scalar) {
    Some(lv) => lv
    None => return Err(ImpossibleEvidence("evidence has zero probability"))
  }
  let evidence_prob = @math.exp(log_evidence)

  let marginals : Array[Marginal] = []
  for q in query_ids {
    let q_var = net.vars[q]
    let probs = match ev_map.get(q) {
      Some(obs) => {
        let p : Array[Double] = Array::make(q_var.states.length(), 0.0)
        p[obs] = 1.0
        p
      }
      None => {
        let (comp_factors, elim_vars) = component_factors_for_var(n, factors, q)
        let q_fac = match
          ve_eliminate(net, comp_factors, elim_vars, max_table) {
          Ok(f) => f
          Err(e) => return Err(e)
        }
        match factor_normalize_univariate(q_fac) {
          Some(p) => p
          None =>
            return Err(ImpossibleEvidence("evidence has zero probability"))
        }
      }
    }
    marginals.push({ variable: q_var.name, states: q_var.states.copy(), probs, })
  }

  Ok({
    method_name: "ve",
    evidence: copy_string_map(evidence),
    log_evidence,
    evidence_prob,
    marginals,
  })
}
