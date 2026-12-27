///|
#derive(Eq, Debug)
pub(all) struct BruteforceRef {
  impossible : Bool
  log_evidence : Double
  evidence_prob : Double
  marginals : Array[Array[Double]]
  mpe_assign : Array[Int32]
  mpe_log_joint : Double
  mpe_joint_prob : Double
  mpe_cond_prob : Double
}

///|
/// Check total joint state space `prod_i |D_i| <= 65,536` and enumerate all joint
/// configurations consistent with `evidence` completely independently of VE/JT.
pub fn bruteforce_reference(
  net : @model.BayesNet,
  evidence : Map[String, String],
) -> Result[BruteforceRef, InferError] {
  let ev_map = match @model.resolve_evidence(net, evidence) {
    Ok(m) => m
    Err(e) => return Err(ModelErr(e))
  }
  let n = net.num_vars()
  let mut total_space = 1
  for i = 0; i < n; i = i + 1 {
    let card = net.vars[i].states.length()
    if total_space > bruteforce_state_limit / card {
      let approx = if total_space > 2147483647 / card {
        2147483647
      } else {
        total_space * card
      }
      return Err(TreewidthLimitExceeded(approx, bruteforce_state_limit))
    }
    total_space = total_space * card
  }

  let assign : Array[Int32] = Array::make(n, 0)
  let unobs : Array[Int32] = []
  for i = 0; i < n; i = i + 1 {
    match ev_map.get(i) {
      Some(obs) => assign[i] = obs
      None => unobs.push(i)
    }
  }

  let marg_scaled : Array[Array[Double]] = Array::makei(n, i => {
    Array::make(net.vars[i].states.length(), 0.0)
  })
  let mut max_log = neg_inf
  let mut sum_scaled = 0.0
  let mut best_mpe_log = neg_inf
  let mut best_mpe_assign : Array[Int32] = Array::make(n, 0)

  let mut done = false
  while !done {
    // Evaluate exact log joint probability directly from CPTs.
    let mut log_p = 0.0
    let mut zero = false
    for i = 0; i < n; i = i + 1 {
      let p = net.cpt_prob(i, assign)
      if p <= 0.0 {
        zero = true
        break
      }
      log_p = log_p + @math.ln(p)
    }
    if !zero {
      if is_neg_inf(max_log) {
        max_log = log_p
      } else if log_p > max_log {
        let scale = @math.exp(max_log - log_p)
        sum_scaled = sum_scaled * scale
        for v = 0; v < n; v = v + 1 {
          for s = 0; s < marg_scaled[v].length(); s = s + 1 {
            marg_scaled[v][s] = marg_scaled[v][s] * scale
          }
        }
        max_log = log_p
      }
      let w = @math.exp(log_p - max_log)
      sum_scaled = sum_scaled + w
      for v = 0; v < n; v = v + 1 {
        marg_scaled[v][assign[v]] = marg_scaled[v][assign[v]] + w
      }
      // Because odometer enumerates `unobs` in exact ascending declaration order,
      // updating strictly beyond floating tie tolerance yields the lexicographically
      // smallest optimal state index vector in declaration order.
      let tie_tol = if is_neg_inf(best_mpe_log) {
        0.0
      } else {
        1.0e-13 *
        (if best_mpe_log.abs() > 1.0 { best_mpe_log.abs() } else { 1.0 })
      }
      if is_neg_inf(best_mpe_log) || log_p > best_mpe_log + tie_tol {
        best_mpe_log = log_p
        best_mpe_assign = assign.copy()
      }
    }

    // Advance mixed-radix odometer over `unobs` (from last variable to first).
    let mut pos = unobs.length() - 1
    while pos >= 0 {
      let v = unobs[pos]
      assign[v] = assign[v] + 1
      if assign[v] < net.vars[v].states.length() {
        break
      }
      assign[v] = 0
      pos = pos - 1
    }
    if pos < 0 {
      done = true
    }
  }

  if is_neg_inf(max_log) || sum_scaled <= 0.0 {
    return Ok({
      impossible: true,
      log_evidence: neg_inf,
      evidence_prob: 0.0,
      marginals: marg_scaled,
      mpe_assign: [],
      mpe_log_joint: neg_inf,
      mpe_joint_prob: 0.0,
      mpe_cond_prob: 0.0,
    })
  }

  let log_evidence = max_log + @math.ln(sum_scaled)
  let evidence_prob = @math.exp(log_evidence)
  for v = 0; v < n; v = v + 1 {
    for s = 0; s < marg_scaled[v].length(); s = s + 1 {
      marg_scaled[v][s] = marg_scaled[v][s] / sum_scaled
    }
  }
  let mpe_joint_prob = @math.exp(best_mpe_log)
  let mpe_cond_prob = clamp_unit(@math.exp(best_mpe_log - log_evidence))

  Ok({
    impossible: false,
    log_evidence,
    evidence_prob,
    marginals: marg_scaled,
    mpe_assign: best_mpe_assign,
    mpe_log_joint: best_mpe_log,
    mpe_joint_prob,
    mpe_cond_prob,
  })
}

///|
/// Independently verify an `InferReport` against brute-force full joint enumeration
/// (requires total state space `<= 65,536`).
pub fn verify_infer_bruteforce(
  net : @model.BayesNet,
  evidence : Map[String, String],
  report : InferReport,
  tol~ : Double = 1.0e-9,
) -> VerifyResult {
  let bf = match bruteforce_reference(net, evidence) {
    Ok(r) => r
    Err(e) => return { passed: false, max_abs_error: 0.0, reason: e.message(), }
  }
  if bf.impossible {
    return {
      passed: false,
      max_abs_error: 0.0,
      reason: "evidence is impossible (P(E) = 0), but report claims a valid posterior",
    }
  }
  if !@model.is_finite(report.evidence_prob) ||
    !@model.is_finite(report.log_evidence) {
    return {
      passed: false,
      max_abs_error: 0.0,
      reason: "report contains non-finite evidence probability",
    }
  }
  let mut max_err = (report.evidence_prob - bf.evidence_prob).abs()
  if max_err > tol {
    return {
      passed: false,
      max_abs_error: max_err,
      reason: "evidence_prob mismatch: reported " +
      report.evidence_prob.to_string() +
      " vs bruteforce " +
      bf.evidence_prob.to_string(),
    }
  }
  let log_err = (report.log_evidence - bf.log_evidence).abs()
  let log_tol = tol *
    (if bf.log_evidence.abs() > 1.0 { bf.log_evidence.abs() } else { 1.0 })
  if log_err > log_tol {
    return {
      passed: false,
      max_abs_error: log_err,
      reason: "log_evidence mismatch: reported " +
      report.log_evidence.to_string() +
      " vs bruteforce " +
      bf.log_evidence.to_string(),
    }
  }

  for m in report.marginals {
    let vid = match net.var_id(m.variable) {
      Some(id) => id
      None =>
        return {
          passed: false,
          max_abs_error: max_err,
          reason: "unknown variable in report: " + m.variable,
        }
    }
    let expected_states = net.vars[vid].states
    if m.states != expected_states ||
      m.probs.length() != expected_states.length() {
      return {
        passed: false,
        max_abs_error: max_err,
        reason: "state list mismatch for variable '" + m.variable + "'",
      }
    }
    let mut sum = 0.0
    for s = 0; s < m.probs.length(); s = s + 1 {
      let p = m.probs[s]
      if !@model.is_finite(p) || p < -tol || p > 1.0 + tol {
        return {
          passed: false,
          max_abs_error: max_err,
          reason: "invalid posterior probability for '" + m.variable + "'",
        }
      }
      sum = sum + p
      let diff = (p - bf.marginals[vid][s]).abs()
      if diff > max_err {
        max_err = diff
      }
      if diff > tol {
        return {
          passed: false,
          max_abs_error: max_err,
          reason: "posterior mismatch on " +
          m.variable +
          "=" +
          expected_states[s] +
          ": reported " +
          p.to_string() +
          " vs bruteforce " +
          bf.marginals[vid][s].to_string(),
        }
      }
    }
    if (sum - 1.0).abs() > tol * m.probs.length().to_double() {
      return {
        passed: false,
        max_abs_error: max_err,
        reason: "posterior probabilities for '" +
        m.variable +
        "' do not sum to 1",
      }
    }
  }

  { passed: true, max_abs_error: max_err, reason: "ok", }
}

///|
/// Independently verify an `MpeReport` against brute-force full joint enumeration
/// (requires total state space `<= 65,536`).
pub fn verify_mpe_bruteforce(
  net : @model.BayesNet,
  evidence : Map[String, String],
  report : MpeReport,
  tol~ : Double = 1.0e-9,
) -> VerifyResult {
  let bf = match bruteforce_reference(net, evidence) {
    Ok(r) => r
    Err(e) => return { passed: false, max_abs_error: 0.0, reason: e.message(), }
  }
  if bf.impossible {
    return {
      passed: false,
      max_abs_error: 0.0,
      reason: "evidence is impossible (P(E) = 0), but MPE report claims a valid assignment",
    }
  }
  let ev_map = match @model.resolve_evidence(net, evidence) {
    Ok(m) => m
    Err(e) => return { passed: false, max_abs_error: 0.0, reason: e.message(), }
  }
  let n = net.num_vars()
  if report.assignment.length() != n {
    return {
      passed: false,
      max_abs_error: 0.0,
      reason: "MPE assignment does not cover all variables",
    }
  }
  let assign : Array[Int32] = Array::make(n, 0)
  for i = 0; i < n; i = i + 1 {
    let v = net.vars[i]
    let st_name = match report.assignment.get(v.name) {
      Some(s) => s
      None =>
        return {
          passed: false,
          max_abs_error: 0.0,
          reason: "missing variable in MPE assignment: " + v.name,
        }
    }
    let sid = match net.state_id(i, st_name) {
      Some(s) => s
      None =>
        return {
          passed: false,
          max_abs_error: 0.0,
          reason: "unknown state '" +
          st_name +
          "' for variable '" +
          v.name +
          "'",
        }
    }
    match ev_map.get(i) {
      Some(obs) =>
        if obs != sid {
          return {
            passed: false,
            max_abs_error: 0.0,
            reason: "MPE assignment contradicts evidence on '" + v.name + "'",
          }
        }
      None => ()
    }
    assign[i] = sid
  }

  let actual_log_joint = canonical_log_joint(net, assign)
  if is_neg_inf(actual_log_joint) {
    return {
      passed: false,
      max_abs_error: 0.0,
      reason: "reported MPE assignment has zero joint probability",
    }
  }
  let opt_tol = tol *
    (if bf.mpe_log_joint.abs() > 1.0 { bf.mpe_log_joint.abs() } else { 1.0 })
  let opt_gap = (actual_log_joint - bf.mpe_log_joint).abs()
  if opt_gap > opt_tol {
    return {
      passed: false,
      max_abs_error: opt_gap,
      reason: "reported MPE assignment is suboptimal: actual log_joint=" +
      actual_log_joint.to_string() +
      " vs optimal " +
      bf.mpe_log_joint.to_string(),
    }
  }

  if !@model.is_finite(report.log_joint) ||
    !@model.is_finite(report.joint_prob) ||
    !@model.is_finite(report.cond_prob) {
    return {
      passed: false,
      max_abs_error: 0.0,
      reason: "MPE report contains non-finite probability",
    }
  }
  let actual_joint = @math.exp(actual_log_joint)
  let actual_cond = clamp_unit(@math.exp(actual_log_joint - bf.log_evidence))
  let err_log = (report.log_joint - actual_log_joint).abs()
  let err_joint = (report.joint_prob - actual_joint).abs()
  let err_cond = (report.cond_prob - actual_cond).abs()
  let mut max_err = err_joint
  if err_cond > max_err {
    max_err = err_cond
  }
  if err_log > opt_tol || err_joint > tol || err_cond > tol {
    return {
      passed: false,
      max_abs_error: max_err,
      reason: "MPE probability mismatch: reported (joint=" +
      report.joint_prob.to_string() +
      ", cond=" +
      report.cond_prob.to_string() +
      ") vs bruteforce (joint=" +
      actual_joint.to_string() +
      ", cond=" +
      actual_cond.to_string() +
      ")",
    }
  }

  { passed: true, max_abs_error: max_err, reason: "ok", }
}

///|
/// Independently verify a `DSepResult` report by checking both:
/// 1. Any reported witness active trail passes independent hop-by-hop `verify_active_trail`;
/// 2. The independence verdict matches fresh Bayes-Ball evaluation.
pub fn verify_dsep_report(
  net : @model.BayesNet,
  report : @graph.DSepResult,
) -> VerifyResult {
  let fresh = match @graph.d_separated(net, report.x, report.y, report.given) {
    Ok(r) => r
    Err(e) => return { passed: false, max_abs_error: 0.0, reason: e.message(), }
  }
  if report.independent {
    if report.witness is Some(_) {
      return {
        passed: false,
        max_abs_error: 0.0,
        reason: "report claims independent=true but also provides a witness trail",
      }
    }
    if !fresh.independent {
      return {
        passed: false,
        max_abs_error: 0.0,
        reason: "report claims independent=true, but active trail exists: " +
        fresh.witness.unwrap().format(),
      }
    }
    return { passed: true, max_abs_error: 0.0, reason: "ok", }
  }
  match report.witness {
    None =>
      {
        passed: false,
        max_abs_error: 0.0,
        reason: "report claims independent=false without an active trail witness",
      }
    Some(trail) =>
      match
        @graph.verify_active_trail(net, report.x, report.y, report.given, trail) {
        Ok(_) =>
          if fresh.independent {
            {
              passed: false,
              max_abs_error: 0.0,
              reason: "inconsistent d-separation verdict",
            }
          } else {
            { passed: true, max_abs_error: 0.0, reason: "ok", }
          }
        Err(err) =>
          { passed: false, max_abs_error: 0.0, reason: err.message(), }
      }
  }
}
