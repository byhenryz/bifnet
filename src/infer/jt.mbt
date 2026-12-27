///|
priv struct CalibratedJt {
  structure : @graph.JunctionTreeStructure
  beliefs : Array[Factor]
  log_evidence : Double
}

///|
fn clique_contains_all(clique : Array[Int32], subset : Array[Int32]) -> Bool {
  for v in subset {
    let mut found = false
    for c in clique {
      if c == v {
        found = true
        break
      }
    }
    if !found {
      return false
    }
  }
  true
}

///|
fn calibrate_junction_tree(
  net : @model.BayesNet,
  ev_map : Map[Int32, Int32],
  max_table : Int32,
) -> Result[CalibratedJt, InferError] {
  if max_table < 1 {
    return Err(InvalidLimit(max_table))
  }
  let jt = @graph.build_junction_tree(net)
  let m = jt.cliques.length()

  // Allocate initial clique potentials (checking max_table guard on every clique).
  let psi : Array[Factor] = []
  for c = 0; c < m; c = c + 1 {
    let f = match factor_ones(net, jt.cliques[c], max_table) {
      Ok(fac) => fac
      Err(e) => return Err(e)
    }
    psi.push(f)
  }

  // Deterministic CPT assignment: first clique containing {child} U parents(child).
  let n = net.num_vars()
  for var_id = 0; var_id < n; var_id = var_id + 1 {
    let cpt = net.cpts[var_id]
    let family : Array[Int32] = cpt.parents.copy()
    family.push(cpt.child)
    let mut assigned = -1
    for c = 0; c < m; c = c + 1 {
      if clique_contains_all(jt.cliques[c], family) {
        assigned = c
        break
      }
    }
    if assigned < 0 {
      abort(
        "internal Junction Tree error: no clique contains family of " +
        net.vars[var_id].name,
      )
    }
    let cpt_fac = match factor_from_cpt(net, var_id, ev_map, false, max_table) {
      Ok(f) => f
      Err(e) => return Err(e)
    }
    psi[assigned] = match
      factor_multiply(net, psi[assigned], cpt_fac, max_table) {
      Ok(f) => f
      Err(e) => return Err(e)
    }
  }

  // Apply evidence indicator functions to every clique containing an observed variable
  // (idempotent 0/1 indicator preserves exact unnormalized joint P(x, E)).
  for c = 0; c < m; c = c + 1 {
    for v in jt.cliques[c] {
      match ev_map.get(v) {
        Some(obs) => psi[c] = factor_apply_indicator(net, psi[c], v, obs)
        None => ()
      }
    }
    if psi[c].is_zero {
      return Err(
        ImpossibleEvidence(
          "clique potential vanished under evidence on clique " + c.to_string(),
        ),
      )
    }
  }

  let beliefs : Array[Factor?] = Array::make(m, None)
  let mut total_log_evidence = 0.0

  // Calibrate each connected component (Junction Forest) independently via
  // two-pass Shafer-Shenoy (Collect -> Distribute).
  for comp in jt.components {
    let root = comp[0]
    let parent : Map[Int32, Int32] = Map([])
    let parent_sepset : Map[Int32, Array[Int32]] = Map([])
    let tree_children : Map[Int32, Array[(Int32, Array[Int32])]] = Map([])
    let preorder : Array[Int32] = []

    for c in comp {
      tree_children[c] = []
    }
    let queue : Array[Int32] = [root]
    let visited : Map[Int32, Bool] = Map([])
    visited[root] = true
    let mut head = 0
    while head < queue.length() {
      let cur = queue[head]
      head = head + 1
      preorder.push(cur)
      let ch_list = tree_children.get(cur).unwrap()
      for nb in jt.neighbors[cur] {
        let nxt = nb.0
        let edge_idx = nb.1
        if !visited.contains(nxt) {
          visited[nxt] = true
          parent[nxt] = cur
          let sep = jt.edges[edge_idx].sepset
          parent_sepset[nxt] = sep
          ch_list.push((nxt, sep))
          queue.push(nxt)
        }
      }
    }

    // Pass 1: Collect (leaves -> root).
    let msg_to_parent : Map[Int32, Factor] = Map([])
    for idx = preorder.length() - 1; idx >= 0; idx = idx - 1 {
      let c = preorder[idx]
      if c == root {
        continue
      }
      let mut prod = psi[c]
      for ch_entry in tree_children.get(c).unwrap() {
        let ch = ch_entry.0
        let msg = msg_to_parent.get(ch).unwrap()
        prod = match factor_multiply(net, prod, msg, max_table) {
          Ok(f) => f
          Err(e) => return Err(e)
        }
      }
      let sep = parent_sepset.get(c).unwrap()
      let upward = factor_marginalize_to(net, prod, sep)
      if upward.is_zero {
        return Err(
          ImpossibleEvidence("zero upward message in Shafer-Shenoy collect"),
        )
      }
      msg_to_parent[c] = upward
    }

    // Pass 2: Distribute (root -> leaves) using prefix/suffix products.
    let msg_from_parent : Map[Int32, Factor] = Map([])
    for c in preorder {
      let ch_list = tree_children.get(c).unwrap()
      let base = if c == root {
        psi[c]
      } else {
        match
          factor_multiply(
            net,
            psi[c],
            msg_from_parent.get(c).unwrap(),
            max_table,
          ) {
          Ok(f) => f
          Err(e) => return Err(e)
        }
      }
      let k = ch_list.length()
      if k == 0 {
        beliefs[c] = Some(base)
        continue
      }
      // prefix[i] = base * prod_{j < i} msg_to_parent[ch_j]
      let prefix : Array[Factor] = [base]
      for i = 0; i < k - 1; i = i + 1 {
        let ch = ch_list[i].0
        let nxt_p = match
          factor_multiply(
            net,
            prefix[i],
            msg_to_parent.get(ch).unwrap(),
            max_table,
          ) {
          Ok(f) => f
          Err(e) => return Err(e)
        }
        prefix.push(nxt_p)
      }
      // Full belief at c = prefix[k-1] * msg_to_parent[ch_{k-1}]
      let full_belief = match
        factor_multiply(
          net,
          prefix[k - 1],
          msg_to_parent.get(ch_list[k - 1].0).unwrap(),
          max_table,
        ) {
        Ok(f) => f
        Err(e) => return Err(e)
      }
      if full_belief.is_zero {
        return Err(
          ImpossibleEvidence("zero clique belief in Shafer-Shenoy distribute"),
        )
      }
      beliefs[c] = Some(full_belief)

      // suffix[i] = prod_{j > i} msg_to_parent[ch_j]
      let unit_fac = match factor_ones(net, [], max_table) {
        Ok(f) => f
        Err(e) => return Err(e)
      }
      let suffix : Array[Factor] = Array::make(k, unit_fac)
      for i = k - 2; i >= 0; i = i - 1 {
        let ch_next = ch_list[i + 1].0
        suffix[i] = match
          factor_multiply(
            net,
            msg_to_parent.get(ch_next).unwrap(),
            suffix[i + 1],
            max_table,
          ) {
          Ok(f) => f
          Err(e) => return Err(e)
        }
      }
      for i = 0; i < k; i = i + 1 {
        let ch = ch_list[i].0
        let sep = ch_list[i].1
        let excl = match factor_multiply(net, prefix[i], suffix[i], max_table) {
          Ok(f) => f
          Err(e) => return Err(e)
        }
        let downward = factor_marginalize_to(net, excl, sep)
        if downward.is_zero {
          return Err(
            ImpossibleEvidence(
              "zero downward message in Shafer-Shenoy distribute",
            ),
          )
        }
        msg_from_parent[ch] = downward
      }
    }

    // Component partition function from root belief.
    let root_belief = beliefs[root].unwrap()
    let scalar = factor_marginalize_to(net, root_belief, [])
    let comp_log_z = match factor_scalar_log(scalar) {
      Some(lv) => lv
      None => return Err(ImpossibleEvidence("evidence has zero probability"))
    }
    total_log_evidence = total_log_evidence + comp_log_z
  }

  let final_beliefs : Array[Factor] = []
  for c = 0; c < m; c = c + 1 {
    final_beliefs.push(beliefs[c].unwrap())
  }
  Ok({
    structure: jt,
    beliefs: final_beliefs,
    log_evidence: total_log_evidence,
  })
}

///|
/// Exact posterior marginals `P(Q | E)` and evidence probability `P(E)` via
/// Shafer-Shenoy Junction Tree (or Junction Forest) calibration.
pub fn infer_jt(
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
  let cal = match calibrate_junction_tree(net, ev_map, max_table) {
    Ok(c) => c
    Err(e) => return Err(e)
  }

  let m = cal.structure.cliques.length()
  let marginals : Array[Marginal] = []
  for q in query_ids {
    let q_var = net.vars[q]
    // Pick smallest-table clique containing q (tie-break smallest clique index).
    let mut best_c = -1
    let mut best_size = 2147483647
    for c = 0; c < m; c = c + 1 {
      if factor_contains_var(cal.beliefs[c], q) {
        let sz = cal.beliefs[c].values.length()
        if sz < best_size {
          best_size = sz
          best_c = c
        }
      }
    }
    let q_fac = factor_marginalize_to(net, cal.beliefs[best_c], [q])
    let probs = match factor_normalize_univariate(q_fac) {
      Some(p) => p
      None => return Err(ImpossibleEvidence("evidence has zero probability"))
    }
    marginals.push({ variable: q_var.name, states: q_var.states.copy(), probs, })
  }

  Ok({
    method_name: "jt",
    evidence: copy_string_map(evidence),
    log_evidence: cal.log_evidence,
    evidence_prob: @math.exp(cal.log_evidence),
    marginals,
  })
}

///|
/// Calibrate the Junction Tree and verify R4 invariants:
/// - Running Intersection Property (RIP)
/// - Maximum single-variable marginal discrepancy across all cliques containing the same variable.
pub fn jt_calibrate_diagnostics(
  net : @model.BayesNet,
  evidence : Map[String, String],
  max_table~ : Int32 = default_max_table_size,
) -> Result[JtDiagnostics, InferError] {
  let ev_map = match @model.resolve_evidence(net, evidence) {
    Ok(m) => m
    Err(e) => return Err(ModelErr(e))
  }
  let cal = match calibrate_junction_tree(net, ev_map, max_table) {
    Ok(c) => c
    Err(e) => return Err(e)
  }
  let rip_ok = @graph.verify_rip(cal.structure, net.num_vars()) is Ok(_)
  let m = cal.structure.cliques.length()
  let n = net.num_vars()
  let mut max_diff = 0.0

  for v = 0; v < n; v = v + 1 {
    let mut first_dist : Array[Double]? = None
    for c = 0; c < m; c = c + 1 {
      if factor_contains_var(cal.beliefs[c], v) {
        let marg = factor_marginalize_to(net, cal.beliefs[c], [v])
        let dist = match factor_normalize_univariate(marg) {
          Some(d) => d
          None =>
            return Err(ImpossibleEvidence("evidence has zero probability"))
        }
        match first_dist {
          None => first_dist = Some(dist)
          Some(ref_d) =>
            for s = 0; s < dist.length(); s = s + 1 {
              let diff = (dist[s] - ref_d[s]).abs()
              if diff > max_diff {
                max_diff = diff
              }
            }
        }
      }
    }
  }

  Ok({
    clique_count: m,
    component_count: cal.structure.components.length(),
    treewidth_upper: cal.structure.treewidth_upper,
    rip_ok,
    max_cross_clique_diff: max_diff,
    log_evidence: cal.log_evidence,
  })
}
