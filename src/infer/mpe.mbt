///|
let neg_inf : Double = -1.0 / 0.0

///|
priv struct LogFactor {
  vars : Array[Int32]
  cards : Array[Int32]
  strides : Array[Int32]
  values : Array[Double]
}

///|
priv struct Backpointer {
  elim_var : Int32
  dep_vars : Array[Int32]
  dep_strides : Array[Int32]
  argmax : Array[Int32]
}

///|
fn is_neg_inf(x : Double) -> Bool {
  x == neg_inf || !@model.is_finite(x)
}

///|
fn prob_to_log(p : Double) -> Double {
  if p <= 0.0 {
    neg_inf
  } else {
    @math.ln(p)
  }
}

///|
fn log_factor_from_cpt(
  net : @model.BayesNet,
  var_id : Int32,
  ev_map : Map[Int32, Int32],
  max_table : Int32,
) -> Result[LogFactor, InferError] {
  let cpt = net.cpts[var_id]
  let orig_vars : Array[Int32] = cpt.parents.copy()
  orig_vars.push(cpt.child)
  let k = orig_vars.length()
  let orig_cards = orig_vars.map(v => net.vars[v].states.length())
  let orig_strides = compute_strides(orig_cards)

  let out_vars : Array[Int32] = []
  let mut fixed_offset = 0
  for i = 0; i < k; i = i + 1 {
    let v = orig_vars[i]
    match ev_map.get(v) {
      Some(obs) => fixed_offset = fixed_offset + obs * orig_strides[i]
      None => out_vars.push(v)
    }
  }
  out_vars.sort()
  let out_size = match checked_table_size(net, out_vars, max_table) {
    Ok(s) => s
    Err(e) => return Err(e)
  }
  let m = out_vars.length()
  let out_cards = out_vars.map(v => net.vars[v].states.length())
  let out_strides = compute_strides(out_cards)
  let axis_orig_stride : Array[Int32] = Array::make(m, 0)
  for pos = 0; pos < m; pos = pos + 1 {
    let target_v = out_vars[pos]
    for i = 0; i < k; i = i + 1 {
      if orig_vars[i] == target_v {
        axis_orig_stride[pos] = orig_strides[i]
        break
      }
    }
  }

  let out_vals : Array[Double] = Array::make(out_size, neg_inf)
  let coords : Array[Int32] = Array::make(m, 0)
  let mut cpt_idx = fixed_offset
  for out_idx = 0; out_idx < out_size; out_idx = out_idx + 1 {
    out_vals[out_idx] = prob_to_log(cpt.table[cpt_idx])
    let mut pos = m - 1
    while pos >= 0 {
      coords[pos] = coords[pos] + 1
      cpt_idx = cpt_idx + axis_orig_stride[pos]
      if coords[pos] < out_cards[pos] {
        break
      }
      cpt_idx = cpt_idx - out_cards[pos] * axis_orig_stride[pos]
      coords[pos] = 0
      pos = pos - 1
    }
  }

  Ok({
    vars: out_vars,
    cards: out_cards,
    strides: out_strides,
    values: out_vals,
  })
}

///|
fn log_factor_add(
  net : @model.BayesNet,
  a : LogFactor,
  b : LogFactor,
  max_table : Int32,
) -> Result[LogFactor, InferError] {
  let out_vars = union_sorted(a.vars, b.vars)
  let out_size = match checked_table_size(net, out_vars, max_table) {
    Ok(s) => s
    Err(e) => return Err(e)
  }
  let m = out_vars.length()
  let out_cards = out_vars.map(v => net.vars[v].states.length())
  let out_strides = compute_strides(out_cards)

  let stride_a : Array[Int32] = Array::make(m, 0)
  let stride_b : Array[Int32] = Array::make(m, 0)
  let mut ia = 0
  let mut ib = 0
  for pos = 0; pos < m; pos = pos + 1 {
    let v = out_vars[pos]
    if ia < a.vars.length() && a.vars[ia] == v {
      stride_a[pos] = a.strides[ia]
      ia = ia + 1
    }
    if ib < b.vars.length() && b.vars[ib] == v {
      stride_b[pos] = b.strides[ib]
      ib = ib + 1
    }
  }

  let out_vals : Array[Double] = Array::make(out_size, neg_inf)
  let coords : Array[Int32] = Array::make(m, 0)
  let mut idx_a = 0
  let mut idx_b = 0
  for out_idx = 0; out_idx < out_size; out_idx = out_idx + 1 {
    let va = a.values[idx_a]
    let vb = b.values[idx_b]
    out_vals[out_idx] = if is_neg_inf(va) || is_neg_inf(vb) {
      neg_inf
    } else {
      va + vb
    }
    let mut pos = m - 1
    while pos >= 0 {
      coords[pos] = coords[pos] + 1
      idx_a = idx_a + stride_a[pos]
      idx_b = idx_b + stride_b[pos]
      if coords[pos] < out_cards[pos] {
        break
      }
      idx_a = idx_a - out_cards[pos] * stride_a[pos]
      idx_b = idx_b - out_cards[pos] * stride_b[pos]
      coords[pos] = 0
      pos = pos - 1
    }
  }

  Ok({
    vars: out_vars,
    cards: out_cards,
    strides: out_strides,
    values: out_vals,
  })
}

///|
fn log_factor_contains(f : LogFactor, target : Int32) -> Bool {
  for v in f.vars {
    if v == target {
      return true
    }
  }
  false
}

///|
fn add_log_factor_list(
  net : @model.BayesNet,
  factors : Array[LogFactor],
  max_table : Int32,
) -> Result[LogFactor, InferError] {
  if factors.is_empty() {
    return Ok({ vars: [], cards: [], strides: [], values: [0.0], })
  }
  let ordered = factors.copy()
  ordered.sort_by((a, b) => {
    if a.values.length() != b.values.length() {
      a.values.length() - b.values.length()
    } else {
      a.vars.length() - b.vars.length()
    }
  })
  let mut acc = ordered[0]
  for i = 1; i < ordered.length(); i = i + 1 {
    acc = match log_factor_add(net, acc, ordered[i], max_table) {
      Ok(f) => f
      Err(e) => return Err(e)
    }
  }
  Ok(acc)
}

///|
fn log_factor_max_out(
  net : @model.BayesNet,
  f : LogFactor,
  elim : Int32,
) -> (LogFactor, Backpointer, Bool) {
  let keep_vars : Array[Int32] = []
  let mut elim_pos = -1
  for pos = 0; pos < f.vars.length(); pos = pos + 1 {
    if f.vars[pos] == elim {
      elim_pos = pos
    } else {
      keep_vars.push(f.vars[pos])
    }
  }
  let out_cards = keep_vars.map(v => net.vars[v].states.length())
  let out_strides = compute_strides(out_cards)
  let mut out_size = 1
  for c in out_cards {
    out_size = out_size * c
  }

  let elim_card = f.cards[elim_pos]
  let elim_stride = f.strides[elim_pos]
  let f_stride_for_out : Array[Int32] = []
  for pos = 0; pos < f.vars.length(); pos = pos + 1 {
    if pos != elim_pos {
      f_stride_for_out.push(f.strides[pos])
    }
  }

  let out_vals : Array[Double] = Array::make(out_size, neg_inf)
  let argmax : Array[Int32] = Array::make(out_size, 0)
  let m = keep_vars.length()
  let coords : Array[Int32] = Array::make(m, 0)
  let mut base_f_idx = 0
  let mut had_tie = false

  for out_idx = 0; out_idx < out_size; out_idx = out_idx + 1 {
    let mut best_v = neg_inf
    let mut best_s = 0
    for s = 0; s < elim_card; s = s + 1 {
      let val = f.values[base_f_idx + s * elim_stride]
      if !is_neg_inf(val) {
        if is_neg_inf(best_v) || val > best_v {
          best_v = val
          best_s = s
        }
      }
    }
    if !is_neg_inf(best_v) {
      let tie_tol = 1.0e-12 *
        (if best_v.abs() > 1.0 { best_v.abs() } else { 1.0 })
      for s = 0; s < elim_card; s = s + 1 {
        if s != best_s {
          let val = f.values[base_f_idx + s * elim_stride]
          if !is_neg_inf(val) && (val - best_v).abs() <= tie_tol {
            had_tie = true
            break
          }
        }
      }
    }
    out_vals[out_idx] = best_v
    argmax[out_idx] = best_s

    let mut pos = m - 1
    while pos >= 0 {
      coords[pos] = coords[pos] + 1
      base_f_idx = base_f_idx + f_stride_for_out[pos]
      if coords[pos] < out_cards[pos] {
        break
      }
      base_f_idx = base_f_idx - out_cards[pos] * f_stride_for_out[pos]
      coords[pos] = 0
      pos = pos - 1
    }
  }

  let reduced : LogFactor = {
    vars: keep_vars,
    cards: out_cards,
    strides: out_strides,
    values: out_vals,
  }
  let bp : Backpointer = {
    elim_var: elim,
    dep_vars: reduced.vars.copy(),
    dep_strides: reduced.strides.copy(),
    argmax,
  }
  (reduced, bp, had_tie)
}

///|
fn canonical_log_joint(net : @model.BayesNet, assign : Array[Int32]) -> Double {
  let mut total = 0.0
  for i = 0; i < net.num_vars(); i = i + 1 {
    let p = net.cpt_prob(i, assign)
    if p <= 0.0 {
      return neg_inf
    }
    total = total + @math.ln(p)
  }
  total
}

///|
fn run_max_product_ve(
  net : @model.BayesNet,
  ev_map : Map[Int32, Int32],
  max_table : Int32,
) -> Result[(Array[Int32], Double, Bool), InferError] {
  let n = net.num_vars()
  let mut pool : Array[LogFactor] = []
  for i = 0; i < n; i = i + 1 {
    let lf = match log_factor_from_cpt(net, i, ev_map, max_table) {
      Ok(f) => f
      Err(e) => return Err(e)
    }
    let mut any_finite = false
    for v in lf.values {
      if !is_neg_inf(v) {
        any_finite = true
        break
      }
    }
    if !any_finite {
      return Err(
        ImpossibleEvidence(
          "no positive-probability configuration consistent with evidence on '" +
          net.vars[i].name +
          "'",
        ),
      )
    }
    pool.push(lf)
  }

  let elim_vars : Array[Int32] = []
  for i = 0; i < n; i = i + 1 {
    if !ev_map.contains(i) {
      elim_vars.push(i)
    }
  }

  // Interaction graph over unobserved vars.
  let adj : Array[Array[Bool]] = Array::makei(n, _ => Array::make(n, false))
  for f in pool {
    for i = 0; i < f.vars.length(); i = i + 1 {
      for j = i + 1; j < f.vars.length(); j = j + 1 {
        adj[f.vars[i]][f.vars[j]] = true
        adj[f.vars[j]][f.vars[i]] = true
      }
    }
  }
  let names = net.vars.map(v => v.name)
  let (elim_order, _) = @graph.min_fill_eliminate(names, adj, elim_vars)

  let bps : Array[Backpointer] = []
  let mut had_tie = false
  for v in elim_order {
    let with_v : Array[LogFactor] = []
    let without_v : Array[LogFactor] = []
    for f in pool {
      if log_factor_contains(f, v) {
        with_v.push(f)
      } else {
        without_v.push(f)
      }
    }
    if with_v.is_empty() {
      // Variable did not appear in any factor (should not happen for unobserved var).
      bps.push({ elim_var: v, dep_vars: [], dep_strides: [], argmax: [0], })
      continue
    }
    let combined = match add_log_factor_list(net, with_v, max_table) {
      Ok(f) => f
      Err(e) => return Err(e)
    }
    let (reduced, bp, local_tie) = log_factor_max_out(net, combined, v)
    if local_tie {
      had_tie = true
    }
    bps.push(bp)
    without_v.push(reduced)
    pool = without_v
  }

  let final_scalar = match add_log_factor_list(net, pool, max_table) {
    Ok(f) => f
    Err(e) => return Err(e)
  }
  if final_scalar.values.length() != 1 || is_neg_inf(final_scalar.values[0]) {
    return Err(
      ImpossibleEvidence(
        "no positive-probability assignment consistent with evidence",
      ),
    )
  }

  let assign : Array[Int32] = Array::make(n, 0)
  for k, v in ev_map {
    assign[k] = v
  }
  for idx = bps.length() - 1; idx >= 0; idx = idx - 1 {
    let bp = bps[idx]
    let mut flat = 0
    for j = 0; j < bp.dep_vars.length(); j = j + 1 {
      flat = flat + assign[bp.dep_vars[j]] * bp.dep_strides[j]
    }
    assign[bp.elim_var] = bp.argmax[flat]
  }
  let exact_log = canonical_log_joint(net, assign)
  if is_neg_inf(exact_log) {
    return Err(
      ImpossibleEvidence(
        "no positive-probability assignment consistent with evidence",
      ),
    )
  }
  Ok((assign, exact_log, had_tie))
}

///|
/// Solve Most Probable Explanation (MPE): `argmax_{x ~ E} P(x)` using log-domain
/// Max-Product VE with exact backpointers and deterministic lexicographical
/// tie-breaking in variable declaration order.
pub fn solve_mpe(
  net : @model.BayesNet,
  evidence : Map[String, String],
  max_table~ : Int32 = default_max_table_size,
) -> Result[MpeReport, InferError] {
  if max_table < 1 {
    return Err(InvalidLimit(max_table))
  }
  let ev_map = match @model.resolve_evidence(net, evidence) {
    Ok(m) => m
    Err(e) => return Err(ModelErr(e))
  }
  let (init_assign, opt_log, had_tie) = match
    run_max_product_ve(net, ev_map, max_table) {
    Ok(r) => r
    Err(e) => return Err(e)
  }

  // If ties existed during Max-Product VE, resolve ties greedily in exact
  // variable declaration order (0..n-1) so the returned assignment is guaranteed
  // to be the lexicographically smallest state index vector achieving `opt_log`.
  let mut best_assign = init_assign
  let mut best_log = opt_log
  if had_tie {
    let tie_tol = 1.0e-13 *
      (if opt_log.abs() > 1.0 { opt_log.abs() } else { 1.0 })
    let fixed : Map[Int32, Int32] = Map([])
    for k, v in ev_map {
      fixed[k] = v
    }
    for v = 0; v < net.num_vars(); v = v + 1 {
      if fixed.contains(v) {
        continue
      }
      let cur_state = best_assign[v]
      if cur_state == 0 {
        fixed[v] = 0
        continue
      }
      let mut chosen = cur_state
      for s = 0; s < cur_state; s = s + 1 {
        fixed[v] = s
        match run_max_product_ve(net, fixed, max_table) {
          Ok((cand_assign, cand_log, _)) =>
            if cand_log >= best_log - tie_tol {
              chosen = s
              best_assign = cand_assign
              if cand_log > best_log {
                best_log = cand_log
              }
              break
            }
          Err(ImpossibleEvidence(_)) => ()
          Err(e) => return Err(e)
        }
      }
      fixed[v] = chosen
    }
  }

  let log_evidence = match compute_log_evidence_ve(net, ev_map, max_table) {
    Ok(le) => le
    Err(e) => return Err(e)
  }

  let assignment : Map[String, String] = Map([])
  for i = 0; i < net.num_vars(); i = i + 1 {
    let v = net.vars[i]
    assignment[v.name] = v.states[best_assign[i]]
  }
  let joint_prob = @math.exp(best_log)
  let cond_prob = clamp_unit(@math.exp(best_log - log_evidence))

  Ok({
    evidence: copy_string_map(evidence),
    assignment,
    log_joint: best_log,
    joint_prob,
    log_evidence,
    cond_prob,
  })
}
