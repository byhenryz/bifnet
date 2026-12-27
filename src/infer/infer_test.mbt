///|
let burglary_bif : String =
  #|network BurglaryAlarm {}
  #|variable B { type discrete [ 2 ] { T, F }; }
  #|variable E { type discrete [ 2 ] { T, F }; }
  #|variable A { type discrete [ 2 ] { T, F }; }
  #|variable J { type discrete [ 2 ] { T, F }; }
  #|variable M { type discrete [ 2 ] { T, F }; }
  #|probability ( B ) { table 0.001, 0.999; }
  #|probability ( E ) { table 0.002, 0.998; }
  #|probability ( A | B, E ) {
  #|  (T, T) 0.95, 0.05;
  #|  (T, F) 0.94, 0.06;
  #|  (F, T) 0.29, 0.71;
  #|  (F, F) 0.001, 0.999;
  #|}
  #|probability ( J | A ) { (T) 0.90, 0.10; (F) 0.05, 0.95; }
  #|probability ( M | A ) { (T) 0.70, 0.30; (F) 0.01, 0.99; }

///|
let asia_bif : String =
  #|network asia {}
  #|variable asia { type discrete [ 2 ] { yes, no }; }
  #|variable tub { type discrete [ 2 ] { yes, no }; }
  #|variable smoke { type discrete [ 2 ] { yes, no }; }
  #|variable lung { type discrete [ 2 ] { yes, no }; }
  #|variable bronc { type discrete [ 2 ] { yes, no }; }
  #|variable either { type discrete [ 2 ] { yes, no }; }
  #|variable xray { type discrete [ 2 ] { yes, no }; }
  #|variable dysp { type discrete [ 2 ] { yes, no }; }
  #|probability ( asia ) { table 0.01, 0.99; }
  #|probability ( tub | asia ) { (yes) 0.05, 0.95; (no) 0.01, 0.99; }
  #|probability ( smoke ) { table 0.5, 0.5; }
  #|probability ( lung | smoke ) { (yes) 0.1, 0.9; (no) 0.01, 0.99; }
  #|probability ( bronc | smoke ) { (yes) 0.6, 0.4; (no) 0.3, 0.7; }
  #|probability ( either | lung, tub ) {
  #|  (yes, yes) 1.0, 0.0; (no, yes) 1.0, 0.0; (yes, no) 1.0, 0.0; (no, no) 0.0, 1.0;
  #|}
  #|probability ( xray | either ) { (yes) 0.98, 0.02; (no) 0.05, 0.95; }
  #|probability ( dysp | bronc, either ) {
  #|  (yes, yes) 0.9, 0.1; (no, yes) 0.7, 0.3; (yes, no) 0.8, 0.2; (no, no) 0.1, 0.9;
  #|}

///|
fn parse_ok(bif : String) -> @model.BayesNet {
  match @model.parse_bif(bif) {
    Ok(n) => n
    Err(e) => abort("parse failed: " + e.message())
  }
}

///|
fn assert_close(
  a : Double,
  b : Double,
  tol : Double,
  label : String,
) -> Unit raise {
  let diff = (a - b).abs()
  if diff > tol || !@model.is_finite(a) || !@model.is_finite(b) {
    fail(
      label +
      ": " +
      a.to_string() +
      " vs " +
      b.to_string() +
      " (diff=" +
      diff.to_string() +
      " > " +
      tol.to_string() +
      ")",
    )
  }
}

///|
fn marginal_prob(
  rep : @infer.InferReport,
  var_name : String,
  state_idx : Int32,
) -> Double {
  for m in rep.marginals {
    if m.variable == var_name {
      return m.probs[state_idx]
    }
  }
  abort("marginal not found: " + var_name)
}

///|
test "R1 Pearl Burglary-Alarm exact VE, JT, explaining-away, MPE, and verify" {
  let net = parse_ok(burglary_bif)
  let ev_jm : Map[String, String] = { "J": "T", "M": "T" }
  let ve = @infer.infer_ve(net, ["B", "E", "A"], ev_jm).unwrap()
  let jt = @infer.infer_jt(net, ["B", "E", "A"], ev_jm).unwrap()

  // PRD R1 golden values (12 decimals, tolerance < 1e-12 against exact, < 1e-12 VE vs JT)
  assert_close(ve.evidence_prob, 0.002084100239, 1.0e-12, "ve P(J=T,M=T)")
  assert_close(jt.evidence_prob, 0.002084100239, 1.0e-12, "jt P(J=T,M=T)")
  assert_close(ve.evidence_prob, jt.evidence_prob, 1.0e-12, "ve vs jt P(E)")

  assert_close(
    marginal_prob(ve, "B", 0),
    0.284171835364,
    1.0e-12,
    "ve P(B=T|JM)",
  )
  assert_close(
    marginal_prob(jt, "B", 0),
    0.284171835364,
    1.0e-12,
    "jt P(B=T|JM)",
  )
  assert_close(
    marginal_prob(ve, "E", 0),
    0.176066838405,
    1.0e-12,
    "ve P(E=T|JM)",
  )
  assert_close(
    marginal_prob(jt, "E", 0),
    0.176066838405,
    1.0e-12,
    "jt P(E=T|JM)",
  )
  assert_close(
    marginal_prob(ve, "A", 0),
    0.760692038863,
    1.0e-12,
    "ve P(A=T|JM)",
  )
  assert_close(
    marginal_prob(jt, "A", 0),
    0.760692038863,
    1.0e-12,
    "jt P(A=T|JM)",
  )

  for i = 0; i < ve.marginals.length(); i = i + 1 {
    for s = 0; s < ve.marginals[i].probs.length(); s = s + 1 {
      assert_close(
        ve.marginals[i].probs[s],
        jt.marginals[i].probs[s],
        1.0e-12,
        "ve vs jt marginal",
      )
    }
  }

  // Explaining away: P(B=T | A=T) vs P(B=T | A=T, E=T)
  let ve_a = @infer.infer_ve(net, ["B"], { "A": "T" }).unwrap()
  let jt_a = @infer.infer_jt(net, ["B"], { "A": "T" }).unwrap()
  assert_close(
    marginal_prob(ve_a, "B", 0),
    0.373551228282,
    1.0e-12,
    "ve P(B=T|A=T)",
  )
  assert_close(
    marginal_prob(jt_a, "B", 0),
    0.373551228282,
    1.0e-12,
    "jt P(B=T|A=T)",
  )

  let ve_ae = @infer.infer_ve(net, ["B"], { "A": "T", "E": "T" }).unwrap()
  let jt_ae = @infer.infer_jt(net, ["B"], { "A": "T", "E": "T" }).unwrap()
  assert_close(
    marginal_prob(ve_ae, "B", 0),
    0.003268423588,
    1.0e-12,
    "ve P(B=T|A=T,E=T)",
  )
  assert_close(
    marginal_prob(jt_ae, "B", 0),
    0.003268423588,
    1.0e-12,
    "jt P(B=T|A=T,E=T)",
  )

  // MPE(J=T, M=T)
  let mpe = @infer.solve_mpe(net, ev_jm).unwrap()
  assert_eq(mpe.assignment, { "B": "F", "E": "F", "A": "T", "J": "T", "M": "T" })
  assert_close(mpe.joint_prob, 0.000628111260, 1.0e-12, "MPE joint")
  assert_close(mpe.cond_prob, 0.301382461480, 1.0e-12, "MPE cond")

  // Independent brute-force verification
  let v_ve = @infer.verify_infer_bruteforce(net, ev_jm, ve, tol=1.0e-12)
  assert_true(v_ve.passed)
  let v_jt = @infer.verify_infer_bruteforce(net, ev_jm, jt, tol=1.0e-12)
  assert_true(v_jt.passed)
  let v_mpe = @infer.verify_mpe_bruteforce(net, ev_jm, mpe, tol=1.0e-12)
  assert_true(v_mpe.passed)
}

///|
test "R3 impossible evidence, disconnected forest, 50-node chain underflow, treewidth guard, tampered verify" {
  // 1. Direct & indirect zero-probability evidence -> ImpossibleEvidence (no NaN)
  let det_bif =
    #|network det {}
    #|variable X { type discrete [ 2 ] { zero, one }; }
    #|variable Y { type discrete [ 2 ] { zero, one }; }
    #|variable Z { type discrete [ 2 ] { zero, one }; }
    #|probability ( X ) { table 0.0, 1.0; }
    #|probability ( Y | X ) { (zero) 1.0, 0.0; (one) 0.0, 1.0; }
    #|probability ( Z ) { table 0.5, 0.5; }
  let det = parse_ok(det_bif)
  // Direct contradiction P(X=zero)=0
  assert_true(
    @infer.infer_ve(det, ["Z"], { "X": "zero" }) is Err(ImpossibleEvidence(_)),
  )
  assert_true(
    @infer.infer_jt(det, ["Z"], { "X": "zero" }) is Err(ImpossibleEvidence(_)),
  )
  assert_true(
    @infer.solve_mpe(det, { "X": "zero" }) is Err(ImpossibleEvidence(_)),
  )
  // Indirect contradiction across disconnected component (query Z, contradict Y=zero)
  assert_true(
    @infer.infer_ve(det, ["Z"], { "Y": "zero" }) is Err(ImpossibleEvidence(_)),
  )
  assert_true(
    @infer.infer_jt(det, ["Z"], { "Y": "zero" }) is Err(ImpossibleEvidence(_)),
  )
  assert_true(
    @infer.solve_mpe(det, { "Y": "zero" }) is Err(ImpossibleEvidence(_)),
  )

  // 2. Disconnected multi-component forest
  let forest_bif =
    #|network forest {}
    #|variable X1 { type discrete [ 2 ] { a, b }; }
    #|variable X2 { type discrete [ 2 ] { a, b }; }
    #|variable Y1 { type discrete [ 2 ] { a, b }; }
    #|variable Y2 { type discrete [ 2 ] { a, b }; }
    #|variable Z { type discrete [ 2 ] { a, b }; }
    #|probability ( X1 ) { table 0.4, 0.6; }
    #|probability ( X2 | X1 ) { (a) 0.9, 0.1; (b) 0.2, 0.8; }
    #|probability ( Y1 ) { table 0.3, 0.7; }
    #|probability ( Y2 | Y1 ) { (a) 0.8, 0.2; (b) 0.1, 0.9; }
    #|probability ( Z ) { table 0.25, 0.75; }
  let forest = parse_ok(forest_bif)
  let ev_f : Map[String, String] = { "X2": "a", "Y2": "b" }
  let ve_f = @infer.infer_ve(forest, [], ev_f).unwrap()
  let jt_f = @infer.infer_jt(forest, [], ev_f).unwrap()
  let mpe_f = @infer.solve_mpe(forest, ev_f).unwrap()
  assert_true(
    @infer.verify_infer_bruteforce(forest, ev_f, ve_f, tol=1.0e-12).passed,
  )
  assert_true(
    @infer.verify_infer_bruteforce(forest, ev_f, jt_f, tol=1.0e-12).passed,
  )
  assert_true(
    @infer.verify_mpe_bruteforce(forest, ev_f, mpe_f, tol=1.0e-12).passed,
  )
  assert_close(ve_f.evidence_prob, jt_f.evidence_prob, 1.0e-12, "forest P(E)")

  // 3. 50-node long chain underflow prevention (both moderate and extreme < 1e-350 evidence)
  let chain_vars : Array[@model.RawVariable] = []
  let chain_cpts : Array[@model.RawCpt] = []
  for i = 0; i < 50; i = i + 1 {
    let name = "N" + i.to_string()
    chain_vars.push({ name, states: ["s0", "s1"], })
    if i == 0 {
      chain_cpts.push({ child: name, parents: [], table: [0.3, 0.7], })
    } else {
      chain_cpts.push({
        child: name,
        parents: ["N" + (i - 1).to_string()],
        table: [0.9999999, 0.0000001, 0.0000001, 0.9999999],
      })
    }
  }
  let chain = @model.BayesNet::from_parts("chain50", chain_vars, chain_cpts).unwrap()
  // Observe every 2nd node alternating s0 / s1 => forces 25 low-prob flips (~1e-175),
  // AND test a second evidence forcing 49 flips (1e-343 < float64 min normal!).
  let ev_chain : Map[String, String] = Map([])
  for i = 0; i < 50; i = i + 2 {
    let st = if i / 2 % 2 == 0 { "s0" } else { "s1" }
    ev_chain["N" + i.to_string()] = st
  }
  let ve_c = @infer.infer_ve(chain, ["N1", "N25", "N49"], ev_chain).unwrap()
  let jt_c = @infer.infer_jt(chain, ["N1", "N25", "N49"], ev_chain).unwrap()
  assert_true(@model.is_finite(ve_c.log_evidence))
  assert_true(ve_c.log_evidence < -300.0)
  assert_close(
    ve_c.log_evidence,
    jt_c.log_evidence,
    1.0e-9,
    "chain50 log_evidence",
  )
  for i = 0; i < ve_c.marginals.length(); i = i + 1 {
    for s = 0; s < 2; s = s + 1 {
      assert_close(
        ve_c.marginals[i].probs[s],
        jt_c.marginals[i].probs[s],
        1.0e-12,
        "chain50 marginal " + ve_c.marginals[i].variable,
      )
    }
  }
  let mpe_c = @infer.solve_mpe(chain, ev_chain).unwrap()
  assert_true(@model.is_finite(mpe_c.log_joint))
  assert_true(@model.is_finite(mpe_c.cond_prob) && mpe_c.cond_prob > 0.0)

  // Extreme underflow (< 1e-350): 49 adjacent flips -> P(E) ~ 1e-343 -> float64 exp underflows to 0,
  // yet log_evidence, marginals, and MPE cond_prob remain exact and finite!
  let ev_extreme : Map[String, String] = Map([])
  for i = 0; i < 49; i = i + 1 {
    ev_extreme["N" + i.to_string()] = if i % 2 == 0 { "s0" } else { "s1" }
  }
  let ve_ex = @infer.infer_ve(chain, ["N49"], ev_extreme).unwrap()
  let jt_ex = @infer.infer_jt(chain, ["N49"], ev_extreme).unwrap()
  assert_true(@model.is_finite(ve_ex.log_evidence))
  assert_true(ve_ex.log_evidence < -750.0)
  assert_close(
    ve_ex.log_evidence,
    jt_ex.log_evidence,
    1.0e-8,
    "extreme log_evidence",
  )
  assert_close(
    marginal_prob(ve_ex, "N49", 0),
    0.9999999,
    1.0e-12,
    "extreme N49=s0",
  )
  assert_close(
    marginal_prob(jt_ex, "N49", 0),
    0.9999999,
    1.0e-12,
    "extreme jt N49=s0",
  )
  let mpe_ex = @infer.solve_mpe(chain, ev_extreme).unwrap()
  assert_close(mpe_ex.cond_prob, 0.9999999, 1.0e-12, "extreme MPE cond_prob")

  // 4. Treewidth guardrail triggers cleanly on explicit limit AND default 1_000_000 limit
  let asia = parse_ok(asia_bif)
  assert_true(
    @infer.infer_jt(asia, ["tub"], Map([]), max_table=4)
    is Err(TreewidthLimitExceeded(_, 4)),
  )
  assert_true(
    @infer.infer_ve(asia, ["tub"], Map([]), max_table=4)
    is Err(TreewidthLimitExceeded(_, 4)),
  )
  assert_true(
    @infer.solve_mpe(asia, Map([]), max_table=4)
    is Err(TreewidthLimitExceeded(_, 4)),
  )

  // Construct a tiny-CPT network whose moral graph forms a 13-node ternary clique (3^13 = 1,594,323 > 1,000,000)
  let tw_vars : Array[@model.RawVariable] = []
  let tw_cpts : Array[@model.RawCpt] = []
  for i = 0; i < 13; i = i + 1 {
    let name = "H" + i.to_string()
    tw_vars.push({ name, states: ["a", "b", "c"], })
    tw_cpts.push({ child: name, parents: [], table: [0.3, 0.3, 0.4], })
  }
  for i = 0; i < 13; i = i + 1 {
    for j = i + 1; j < 13; j = j + 1 {
      let cname = "C_" + i.to_string() + "_" + j.to_string()
      tw_vars.push({ name: cname, states: ["0", "1"], })
      let tbl : Array[Double] = []
      for _r = 0; _r < 9; _r = _r + 1 {
        tbl.push(0.5)
        tbl.push(0.5)
      }
      tw_cpts.push({
        child: cname,
        parents: ["H" + i.to_string(), "H" + j.to_string()],
        table: tbl,
      })
    }
  }
  let dense_net = @model.BayesNet::from_parts("dense_k13", tw_vars, tw_cpts).unwrap()
  assert_true(
    @infer.infer_jt(dense_net, ["H0"], Map([]))
    is Err(TreewidthLimitExceeded(_, 1_000_000)),
  )
  assert_true(
    @infer.infer_ve(dense_net, ["H0"], Map([]))
    is Err(TreewidthLimitExceeded(_, 1_000_000)),
  )
  assert_true(
    @infer.solve_mpe(dense_net, Map([]))
    is Err(TreewidthLimitExceeded(_, 1_000_000)),
  )

  // All-variables-observed edge case on Burglary-Alarm
  let burg = parse_ok(burglary_bif)
  let ev_all : Map[String, String] = {
    "B": "F",
    "E": "F",
    "A": "T",
    "J": "T",
    "M": "T",
  }
  let ve_all = @infer.infer_ve(burg, ["B", "A"], ev_all).unwrap()
  let jt_all = @infer.infer_jt(burg, ["B", "A"], ev_all).unwrap()
  let mpe_all = @infer.solve_mpe(burg, ev_all).unwrap()
  assert_close(ve_all.evidence_prob, 0.000628111260, 1.0e-12, "all-obs ve P(E)")
  assert_close(jt_all.evidence_prob, 0.000628111260, 1.0e-12, "all-obs jt P(E)")
  assert_close(mpe_all.cond_prob, 1.0, 1.0e-12, "all-obs mpe cond_prob")
  assert_eq(marginal_prob(ve_all, "B", 1), 1.0)
  assert_eq(marginal_prob(jt_all, "A", 0), 1.0)

  // 5. Tampered report rejection in verify
  let ev_b : Map[String, String] = { "J": "T", "M": "T" }
  let good_inf = @infer.infer_jt(burg, ["B", "E", "A"], ev_b).unwrap()
  let bad_probs = good_inf.marginals[0].probs.copy()
  bad_probs[0] = bad_probs[0] + 0.01
  bad_probs[1] = bad_probs[1] - 0.01
  let bad_marginals = good_inf.marginals.copy()
  bad_marginals[0] = { ..good_inf.marginals[0], probs: bad_probs, }
  let tampered_inf : @infer.InferReport = {
    ..good_inf,
    marginals: bad_marginals,
  }
  assert_false(@infer.verify_infer_bruteforce(burg, ev_b, tampered_inf).passed)

  let good_mpe = @infer.solve_mpe(burg, ev_b).unwrap()
  let bad_assign : Map[String, String] = Map([])
  for k, v in good_mpe.assignment {
    bad_assign[k] = v
  }
  bad_assign["B"] = "T"
  let tampered_mpe : @infer.MpeReport = { ..good_mpe, assignment: bad_assign, }
  assert_false(@infer.verify_mpe_bruteforce(burg, ev_b, tampered_mpe).passed)

  let good_dsep = @graph.d_separated(burg, ["B"], ["E"], ["J"]).unwrap()
  assert_true(@infer.verify_dsep_report(burg, good_dsep).passed)
  let tampered_dsep : @graph.DSepResult = {
    ..good_dsep,
    independent: true,
    witness: None,
  }
  assert_false(@infer.verify_dsep_report(burg, tampered_dsep).passed)
}

///|
test "MPE deterministic declaration-order tie breaking even under reversed elimination" {
  // Construct X0 -> X1 with symmetric XOR-like CPT so (0,1) and (1,0) tie at P=0.5 each.
  // Give X0 lower degree or same degree so Min-Fill eliminates X0 before X1,
  // testing that declaration-order tie-breaker picks (X0=0, X1=1) over (X0=1, X1=0)!
  let bif =
    #|network tie_test {}
    #|variable X0 { type discrete [ 2 ] { s0, s1 }; }
    #|variable X1 { type discrete [ 2 ] { s0, s1 }; }
    #|variable X2 { type discrete [ 2 ] { s0, s1 }; }
    #|probability ( X0 ) { table 0.5, 0.5; }
    #|probability ( X1 | X0 ) { (s0) 0.0, 1.0; (s1) 1.0, 0.0; }
    #|probability ( X2 | X1 ) { (s0) 0.5, 0.5; (s1) 0.5, 0.5; }
  let net = parse_ok(bif)
  let mpe = @infer.solve_mpe(net, Map([])).unwrap()
  let bf = @infer.bruteforce_reference(net, Map([])).unwrap()
  assert_eq(bf.mpe_assign, [0, 1, 0])
  assert_eq(mpe.assignment, { "X0": "s0", "X1": "s1", "X2": "s0" })
  assert_true(
    @infer.verify_mpe_bruteforce(net, Map([]), mpe, tol=1.0e-12).passed,
  )
}

///|
test "R4 junction tree RIP and cross-clique marginal agreement < 1e-12" {
  let diamond_bif =
    #|network diamond {}
    #|variable A { type discrete [ 2 ] { t, f }; }
    #|variable B { type discrete [ 2 ] { t, f }; }
    #|variable C { type discrete [ 2 ] { t, f }; }
    #|variable D { type discrete [ 2 ] { t, f }; }
    #|probability ( A ) { table 0.35, 0.65; }
    #|probability ( B | A ) { (t) 0.8, 0.2; (f) 0.25, 0.75; }
    #|probability ( C | A ) { (t) 0.7, 0.3; (f) 0.15, 0.85; }
    #|probability ( D | B, C ) {
    #|  (t, t) 0.9, 0.1; (t, f) 0.6, 0.4; (f, t) 0.5, 0.5; (f, f) 0.1, 0.9;
    #|}
  let forest_bif =
    #|network forest {}
    #|variable A { type discrete [ 2 ] { a, b }; }
    #|variable B { type discrete [ 2 ] { a, b }; }
    #|variable C { type discrete [ 2 ] { a, b }; }
    #|variable D { type discrete [ 2 ] { a, b }; }
    #|probability ( A ) { table 0.4, 0.6; }
    #|probability ( B | A ) { (a) 0.9, 0.1; (b) 0.2, 0.8; }
    #|probability ( C ) { table 0.3, 0.7; }
    #|probability ( D | C ) { (a) 0.8, 0.2; (b) 0.1, 0.9; }

  let cases : Array[(@model.BayesNet, Map[String, String])] = [
    (parse_ok(burglary_bif), Map([])),
    (parse_ok(burglary_bif), { "J": "T", "M": "T" }),
    (parse_ok(asia_bif), Map([])),
    (parse_ok(asia_bif), { "smoke": "yes", "dysp": "yes" }),
    (parse_ok(diamond_bif), Map([])),
    (parse_ok(diamond_bif), { "D": "t" }),
    (parse_ok(forest_bif), { "B": "a", "D": "b" }),
  ]
  for pair in cases {
    let (net, ev) = pair
    let diag = @infer.jt_calibrate_diagnostics(net, ev).unwrap()
    assert_true(diag.rip_ok)
    assert_true(diag.max_cross_clique_diff < 1.0e-12)
  }
}

///|
priv struct Rng {
  mut state : UInt64
}

///|
fn Rng::next_u64(self : Rng) -> UInt64 {
  self.state = self.state + 0x9E3779B97F4A7C15UL
  let mut z = self.state
  z = (z ^ (z >> 30)) * 0xBF58476D1CE4E5B9UL
  z = (z ^ (z >> 27)) * 0x94D049BB133111EBUL
  z ^ (z >> 31)
}

///|
fn Rng::next_int(self : Rng, bound : Int32) -> Int32 {
  (self.next_u64() % bound.to_uint64()).to_int()
}

///|
fn Rng::next_unit(self : Rng) -> Double {
  (self.next_u64() >> 11).to_double() / 9007199254740992.0
}

///|
/// Independent brute-force simple-path DFS to verify d-separation soundness,
/// completeness, and shortest trail length on small DAGs.
fn bruteforce_shortest_active_len(
  net : @model.BayesNet,
  x_ids : Array[Int32],
  y_ids : Array[Int32],
  z_ids : Array[Int32],
) -> Int32? {
  let n = net.num_vars()
  let in_y : Array[Bool] = Array::make(n, false)
  let in_z : Array[Bool] = Array::make(n, false)
  for y in y_ids {
    in_y[y] = true
  }
  for z in z_ids {
    in_z[z] = true
  }
  for x in x_ids {
    if in_y[x] && !in_z[x] {
      return Some(0)
    }
  }
  let has_desc = @graph.compute_has_desc_in_z(net, z_ids)
  let adj : Array[Array[(Int32, Int32)]] = Array::makei(n, _ => [])
  // dir: 1 = Forward (u -> v), 2 = Backward (u <- v)
  for u = 0; u < n; u = u + 1 {
    for c in net.children[u] {
      adj[u].push((c, 1))
    }
    for p in net.cpts[u].parents {
      adj[u].push((p, 2))
    }
  }
  let visited : Array[Bool] = Array::make(n, false)
  let mut best : Int32? = None

  fn dfs(u : Int32, incoming : Int32, depth : Int32) -> Unit {
    match best {
      Some(b) if depth >= b => return
      _ => ()
    }
    if depth > 0 && in_y[u] && !in_z[u] {
      best = Some(depth)
      return
    }
    for e in adj[u] {
      let (v, dir) = e
      if visited[v] {
        continue
      }
      let ok = match incoming {
        0 => true
        2 => !in_z[u]
        1 => if dir == 1 { !in_z[u] } else { has_desc[u] }
        _ => false
      }
      if ok {
        visited[v] = true
        dfs(v, dir, depth + 1)
        visited[v] = false
      }
    }
  }

  for x in x_ids {
    if !in_z[x] {
      visited[x] = true
      dfs(x, 0, 0)
      visited[x] = false
    }
  }
  best
}

///|
fn gen_random_bn(rng : Rng, idx : Int32) -> @model.BayesNet {
  let n = 4 + rng.next_int(7) // 4..10 nodes
  // Choose 2 or 3 states per node keeping total state space <= 16,384 (<= 65,536).
  let cards : Array[Int32] = []
  let mut prod = 1
  for _i = 0; _i < n; _i = _i + 1 {
    let want3 = rng.next_int(3) == 0
    let c = if want3 &&
      prod * 3 <= 16384 &&
      prod * 3 * (1 << (n - 1 - _i)) <= 32768 {
      3
    } else {
      2
    }
    cards.push(c)
    prod = prod * c
  }
  let raw_vars : Array[@model.RawVariable] = []
  for i = 0; i < n; i = i + 1 {
    let states : Array[String] = Array::makei(cards[i], s => "s" + s.to_string())
    raw_vars.push({ name: "V" + i.to_string(), states, })
  }
  let raw_cpts : Array[@model.RawCpt] = []
  for i = 0; i < n; i = i + 1 {
    let parents : Array[String] = []
    let mut num_combos = 1
    // Allow up to 3 parents from earlier nodes (guaranteed acyclic DAG).
    for p = 0; p < i; p = p + 1 {
      if parents.length() < 3 && rng.next_int(100) < 35 {
        parents.push("V" + p.to_string())
        num_combos = num_combos * cards[p]
      }
    }
    let child_card = cards[i]
    let table : Array[Double] = []
    for _row = 0; _row < num_combos; _row = _row + 1 {
      let mode = rng.next_int(10)
      if mode < 2 {
        // 20% deterministic 0/1 CPT row
        let win = rng.next_int(child_card)
        for s = 0; s < child_card; s = s + 1 {
          table.push(if s == win { 1.0 } else { 0.0 })
        }
      } else {
        let weights : Array[Double] = []
        let mut sum = 0.0
        for _s = 0; _s < child_card; _s = _s + 1 {
          let w = 0.05 + rng.next_unit()
          weights.push(w)
          sum = sum + w
        }
        let mut acc = 0.0
        for s = 0; s < child_card; s = s + 1 {
          if s + 1 == child_card {
            let rem = 1.0 - acc
            table.push(
              if rem < 0.0 {
                0.0
              } else if rem > 1.0 {
                1.0
              } else {
                rem
              },
            )
          } else {
            let p_val = weights[s] / sum
            table.push(p_val)
            acc = acc + p_val
          }
        }
      }
    }
    raw_cpts.push({ child: "V" + i.to_string(), parents, table, })
  }
  @model.BayesNet::from_parts("rand_" + idx.to_string(), raw_vars, raw_cpts).unwrap()
}

///|
test "R5 200 fixed-seed random BNs: VE, JT, MPE, RIP, and d-sep vs independent brute force" {
  let rng : Rng = { state: 0x20261213B1F00001UL, }
  let mut possible_count = 0
  let mut impossible_count = 0

  for case_idx = 0; case_idx < 200; case_idx = case_idx + 1 {
    let net = gen_random_bn(rng, case_idx)
    let n = net.num_vars()

    // Random evidence of size 0..3
    let ev_count = rng.next_int(4)
    let evidence : Map[String, String] = Map([])
    for _e = 0; _e < ev_count; _e = _e + 1 {
      let vid = rng.next_int(n)
      let v = net.vars[vid]
      if !evidence.contains(v.name) {
        let sid = rng.next_int(v.states.length())
        evidence[v.name] = v.states[sid]
      }
    }

    let bf = @infer.bruteforce_reference(net, evidence).unwrap()
    let ve_res = @infer.infer_ve(net, [], evidence)
    let jt_res = @infer.infer_jt(net, [], evidence)
    let mpe_res = @infer.solve_mpe(net, evidence)

    if bf.impossible {
      impossible_count = impossible_count + 1
      assert_true(ve_res is Err(ImpossibleEvidence(_)))
      assert_true(jt_res is Err(ImpossibleEvidence(_)))
      assert_true(mpe_res is Err(ImpossibleEvidence(_)))
    } else {
      possible_count = possible_count + 1
      let ve = ve_res.unwrap()
      let jt = jt_res.unwrap()
      let mpe = mpe_res.unwrap()

      assert_close(
        ve.evidence_prob,
        bf.evidence_prob,
        1.0e-12,
        "rand " + case_idx.to_string() + " ve P(E)",
      )
      assert_close(
        jt.evidence_prob,
        bf.evidence_prob,
        1.0e-12,
        "rand " + case_idx.to_string() + " jt P(E)",
      )
      assert_close(
        ve.evidence_prob,
        jt.evidence_prob,
        1.0e-12,
        "rand " + case_idx.to_string() + " ve vs jt P(E)",
      )

      for vid = 0; vid < n; vid = vid + 1 {
        let card = net.vars[vid].states.length()
        for s = 0; s < card; s = s + 1 {
          assert_close(
            ve.marginals[vid].probs[s],
            bf.marginals[vid][s],
            1.0e-12,
            "rand " + case_idx.to_string() + " ve marg",
          )
          assert_close(
            jt.marginals[vid].probs[s],
            bf.marginals[vid][s],
            1.0e-12,
            "rand " + case_idx.to_string() + " jt marg",
          )
          assert_close(
            ve.marginals[vid].probs[s],
            jt.marginals[vid].probs[s],
            1.0e-12,
            "rand " + case_idx.to_string() + " ve vs jt marg",
          )
        }
      }

      // Verify MPE exact joint, cond, and assignment (declaration-order tie break)
      assert_close(
        mpe.joint_prob,
        bf.mpe_joint_prob,
        1.0e-12,
        "rand " + case_idx.to_string() + " mpe joint",
      )
      assert_close(
        mpe.cond_prob,
        bf.mpe_cond_prob,
        1.0e-12,
        "rand " + case_idx.to_string() + " mpe cond",
      )
      for vid = 0; vid < n; vid = vid + 1 {
        let v = net.vars[vid]
        assert_eq(
          mpe.assignment.get(v.name),
          Some(v.states[bf.mpe_assign[vid]]),
        )
      }

      // Verify Junction Tree RIP & cross-clique consistency on every random BN
      let diag = @infer.jt_calibrate_diagnostics(net, evidence).unwrap()
      assert_true(diag.rip_ok)
      assert_true(diag.max_cross_clique_diff < 1.0e-12)
    }

    // 3 random d-separation queries per BN (600 total) checked against independent simple-path DFS
    for _q = 0; _q < 3; _q = _q + 1 {
      let x_id = rng.next_int(n)
      let y_id = rng.next_int(n)
      let z_ids : Array[Int32] = []
      let z_names : Array[String] = []
      let z_count = rng.next_int(3)
      for _k = 0; _k < z_count; _k = _k + 1 {
        let zid = rng.next_int(n)
        if !z_ids.contains(zid) {
          z_ids.push(zid)
          z_names.push(net.vars[zid].name)
        }
      }
      let res = @graph.d_separated(
        net,
        [net.vars[x_id].name],
        [net.vars[y_id].name],
        z_names,
      ).unwrap()
      let bf_len = bruteforce_shortest_active_len(net, [x_id], [y_id], z_ids)
      match bf_len {
        None => {
          assert_true(res.independent)
          assert_eq(res.witness, None)
        }
        Some(expected_hops) => {
          assert_false(res.independent)
          let w = res.witness.unwrap()
          assert_eq(w.edges.length(), expected_hops)
          assert_true(@infer.verify_dsep_report(net, res).passed)
        }
      }
    }
  }

  assert_eq(possible_count + impossible_count, 200)
  assert_true(possible_count > 150)
  assert_true(impossible_count > 0)
}
