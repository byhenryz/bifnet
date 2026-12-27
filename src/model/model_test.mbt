///|
let burglary_bif : String =
  #|// Pearl's classic Burglary-Alarm Bayesian Network
  #|/* Multi-line
  #|   comment */
  #|network BurglaryAlarm {
  #|  property "author" = "Judea Pearl";
  #|}
  #|variable B {
  #|  type discrete [ 2 ] { T, F };
  #|}
  #|variable E {
  #|  type discrete [ 2 ] { T, F };
  #|}
  #|variable A {
  #|  type discrete [ 2 ] { T, F };
  #|}
  #|variable J {
  #|  type discrete [ 2 ] { T, F };
  #|}
  #|variable M {
  #|  type discrete [ 2 ] { T, F };
  #|}
  #|probability ( B ) {
  #|  table 0.001, 0.999;
  #|}
  #|probability ( E ) {
  #|  table 0.002, 0.998;
  #|}
  #|probability ( A | B, E ) {
  #|  (T, T) 0.95, 0.05;
  #|  (T, F) 0.94, 0.06;
  #|  (F, T) 0.29, 0.71;
  #|  (F, F) 0.001, 0.999;
  #|}
  #|probability ( J | A ) {
  #|  (T) 0.90, 0.10;
  #|  (F) 0.05, 0.95;
  #|}
  #|probability ( M | A ) {
  #|  (T) 0.70, 0.30;
  #|  (F) 0.01, 0.99;
  #|}

///|
let asia_bif : String =
  #|network asia {
  #|}
  #|variable asia {
  #|  type discrete [ 2 ] { yes, no };
  #|}
  #|variable tub {
  #|  type discrete [ 2 ] { yes, no };
  #|}
  #|variable smoke {
  #|  type discrete [ 2 ] { yes, no };
  #|}
  #|variable lung {
  #|  type discrete [ 2 ] { yes, no };
  #|}
  #|variable bronc {
  #|  type discrete [ 2 ] { yes, no };
  #|}
  #|variable either {
  #|  type discrete [ 2 ] { yes, no };
  #|}
  #|variable xray {
  #|  type discrete [ 2 ] { yes, no };
  #|}
  #|variable dysp {
  #|  type discrete [ 2 ] { yes, no };
  #|}
  #|probability ( asia ) {
  #|  table 0.01, 0.99;
  #|}
  #|probability ( tub | asia ) {
  #|  (yes) 0.05, 0.95;
  #|  (no) 0.01, 0.99;
  #|}
  #|probability ( smoke ) {
  #|  table 0.5, 0.5;
  #|}
  #|probability ( lung | smoke ) {
  #|  (yes) 0.1, 0.9;
  #|  (no) 0.01, 0.99;
  #|}
  #|probability ( bronc | smoke ) {
  #|  (yes) 0.6, 0.4;
  #|  (no) 0.3, 0.7;
  #|}
  #|probability ( either | lung, tub ) {
  #|  (yes, yes) 1.0, 0.0;
  #|  (no, yes) 1.0, 0.0;
  #|  (yes, no) 1.0, 0.0;
  #|  (no, no) 0.0, 1.0;
  #|}
  #|probability ( xray | either ) {
  #|  (yes) 0.98, 0.02;
  #|  (no) 0.05, 0.95;
  #|}
  #|probability ( dysp | bronc, either ) {
  #|  (yes, yes) 0.9, 0.1;
  #|  (no, yes) 0.7, 0.3;
  #|  (yes, no) 0.8, 0.2;
  #|  (no, no) 0.1, 0.9;
  #|}

///|
test "parse burglary-alarm and verify structure and kahn topo order" {
  let net = match @model.parse_bif(burglary_bif) {
    Ok(n) => n
    Err(e) => fail("expected ok, got: " + e.message())
  }
  assert_eq(net.name, "BurglaryAlarm")
  assert_eq(net.num_vars(), 5)
  assert_eq(net.edge_count, 4)
  assert_eq(net.max_in_degree, 2)
  // Kahn lexicographical order: B and E are roots (B < E), then A, then J < M
  assert_eq(net.topo_names(), ["B", "E", "A", "J", "M"])
  // Verify CPT lookup P(A=T | B=F, E=T) = 0.29
  assert_eq(net.cpt_prob(2, [1, 0, 0, 0, 0]), 0.29)
}

///|
test "parse asia and roundtrip format_bif" {
  let net = match @model.parse_bif(asia_bif) {
    Ok(n) => n
    Err(e) => fail("expected ok, got: " + e.message())
  }
  assert_eq(net.num_vars(), 8)
  assert_eq(net.edge_count, 8)
  assert_eq(net.max_in_degree, 2)
  assert_eq(net.topo_names(), [
    "asia", "smoke", "bronc", "lung", "tub", "either", "dysp", "xray",
  ])
  let serialized = @model.format_bif(net)
  let reparsed = match @model.parse_bif(serialized) {
    Ok(n) => n
    Err(e) => fail("roundtrip failed: " + e.message())
  }
  assert_eq(reparsed, net)
}

///|
test "parse quoted names, special bnlearn state tokens, and conditional table" {
  let bif =
    #|network "Special Net" {
    #|  property version = 1.0;
    #|}
    #|variable "Chest Xray" {
    #|  property position = (10, 20);
    #|  type discrete [ 3 ] { Normal, Asy/Patch, ">=7.5" };
    #|}
    #|variable Age {
    #|  type discrete [ 3 ] { <5, 5-12, 12+ };
    #|}
    #|variable Outcome {
    #|  type discrete [ 2 ] { 0, 1 };
    #|}
    #|probability ( "Chest Xray" ) {
    #|  table 0.5, 0.3, 0.2;
    #|}
    #|probability ( Age ) {
    #|  table 0.2, 0.3, 0.5;
    #|}
    #|probability ( Outcome | Age ) {
    #|  table 0.1, 0.9, 0.4, 0.6, 0.8, 0.2;
    #|}
  let net = match @model.parse_bif(bif) {
    Ok(n) => n
    Err(e) => fail("expected ok, got: " + e.message())
  }
  assert_eq(net.name, "Special Net")
  assert_eq(net.vars[0].states, ["Normal", "Asy/Patch", ">=7.5"])
  assert_eq(net.vars[1].states, ["<5", "5-12", "12+"])
  // Row-major conditional table: Age=5-12 (idx 1), Outcome=0 (idx 0) -> 0.4
  assert_eq(net.cpt_prob(2, [0, 1, 0]), 0.4)
  assert_eq(net.cpt_prob(2, [0, 2, 1]), 0.2)
  // Roundtrip preserves quoted names and special tokens
  let reparsed = match @model.parse_bif(@model.format_bif(net)) {
    Ok(n) => n
    Err(e) => fail("roundtrip failed: " + e.message())
  }
  assert_eq(reparsed, net)
}

///|
test "preserve raw probabilities within 1e-6 without silent renormalization" {
  let bif =
    #|network approx {}
    #|variable X { type discrete [ 2 ] { a, b }; }
    #|probability ( X ) { table 0.5, 0.4999995; }
  let net = match @model.parse_bif(bif) {
    Ok(n) => n
    Err(e) => fail("expected ok within 1e-6, got: " + e.message())
  }
  assert_eq(net.cpts[0].table[0], 0.5)
  assert_eq(net.cpts[0].table[1], 0.4999995)
  assert_true(net.max_cpt_row_error <= 1.0e-6)
  assert_true(net.max_cpt_row_error > 4.0e-7)
}

///|
test "reject invalid models (R3)" {
  // 1. Self-loop
  let self_loop =
    #|network g {}
    #|variable A { type discrete [ 2 ] { t, f }; }
    #|probability ( A | A ) {
    #|  (t) 0.5, 0.5;
    #|  (f) 0.5, 0.5;
    #|}
  assert_eq(@model.parse_bif(self_loop), Err(CycleDetected(["A", "A"])))

  // 2. 3-node directed cycle
  let cycle3 =
    #|network g {}
    #|variable A { type discrete [ 2 ] { t, f }; }
    #|variable B { type discrete [ 2 ] { t, f }; }
    #|variable C { type discrete [ 2 ] { t, f }; }
    #|probability ( A | C ) { (t) 0.5, 0.5; (f) 0.5, 0.5; }
    #|probability ( B | A ) { (t) 0.5, 0.5; (f) 0.5, 0.5; }
    #|probability ( C | B ) { (t) 0.5, 0.5; (f) 0.5, 0.5; }
  assert_eq(@model.parse_bif(cycle3), Err(CycleDetected(["A", "B", "C", "A"])))

  // 3. Duplicate variable
  let dup_var =
    #|network g {}
    #|variable A { type discrete [ 2 ] { t, f }; }
    #|variable A { type discrete [ 2 ] { t, f }; }
    #|probability ( A ) { table 0.5, 0.5; }
  assert_eq(@model.parse_bif(dup_var), Err(DuplicateVariable("A")))

  // 4. Duplicate state
  let dup_state =
    #|network g {}
    #|variable A { type discrete [ 2 ] { t, t }; }
    #|probability ( A ) { table 0.5, 0.5; }
  assert_eq(@model.parse_bif(dup_state), Err(DuplicateState("A", "t")))

  // 5. Invalid state count (k < 2 and mismatch)
  let one_state =
    #|network g {}
    #|variable A { type discrete [ 1 ] { t }; }
    #|probability ( A ) { table 1.0; }
  assert_eq(@model.parse_bif(one_state), Err(InvalidStateCount("A", 1, 1)))

  let mismatch_k =
    #|network g {}
    #|variable A { type discrete [ 3 ] { t, f }; }
    #|probability ( A ) { table 0.5, 0.5; }
  assert_eq(@model.parse_bif(mismatch_k), Err(InvalidStateCount("A", 3, 2)))

  // 6. Undeclared parent
  let unknown_parent =
    #|network g {}
    #|variable A { type discrete [ 2 ] { t, f }; }
    #|probability ( A | Ghost ) { (t) 0.5, 0.5; (f) 0.5, 0.5; }
  assert_eq(@model.parse_bif(unknown_parent), Err(UnknownVariable("Ghost")))

  // 7. Duplicate parent
  let dup_parent =
    #|network g {}
    #|variable P { type discrete [ 2 ] { t, f }; }
    #|variable A { type discrete [ 2 ] { t, f }; }
    #|probability ( P ) { table 0.5, 0.5; }
    #|probability ( A | P, P ) {
    #|  (t, t) 0.5, 0.5; (t, f) 0.5, 0.5; (f, t) 0.5, 0.5; (f, f) 0.5, 0.5;
    #|}
  assert_eq(@model.parse_bif(dup_parent), Err(DuplicateParent("A", "P")))

  // 8. Missing parent combination
  let missing_row =
    #|network g {}
    #|variable P { type discrete [ 2 ] { t, f }; }
    #|variable A { type discrete [ 2 ] { t, f }; }
    #|probability ( P ) { table 0.5, 0.5; }
    #|probability ( A | P ) { (t) 0.5, 0.5; }
  assert_eq(
    @model.parse_bif(missing_row),
    Err(MissingParentAssignment("A", "(f)")),
  )

  // 9. Duplicate parent combination
  let dup_row =
    #|network g {}
    #|variable P { type discrete [ 2 ] { t, f }; }
    #|variable A { type discrete [ 2 ] { t, f }; }
    #|probability ( P ) { table 0.5, 0.5; }
    #|probability ( A | P ) { (t) 0.5, 0.5; (t) 0.4, 0.6; }
  assert_eq(
    @model.parse_bif(dup_row),
    Err(DuplicateParentAssignment("A", "(t)")),
  )

  // 10. Negative / >1 / NaN probability
  let neg_prob =
    #|network g {}
    #|variable A { type discrete [ 2 ] { t, f }; }
    #|probability ( A ) { table -0.1, 1.1; }
  assert_true(
    @model.parse_bif(neg_prob) is Err(InvalidProbabilityValue("A", _)),
  )

  let over_one =
    #|network g {}
    #|variable A { type discrete [ 2 ] { t, f }; }
    #|probability ( A ) { table 1.2, 0.0; }
  assert_true(
    @model.parse_bif(over_one) is Err(InvalidProbabilityValue("A", _)),
  )

  let nan_prob =
    #|network g {}
    #|variable A { type discrete [ 2 ] { t, f }; }
    #|probability ( A ) { table NaN, 1.0; }
  assert_true(
    @model.parse_bif(nan_prob) is Err(InvalidProbabilityValue("A", _)),
  )

  // 11. Row sum deviation > 1e-6
  let bad_sum =
    #|network g {}
    #|variable A { type discrete [ 2 ] { t, f }; }
    #|probability ( A ) { table 0.5, 0.500002; }
  assert_true(@model.parse_bif(bad_sum) is Err(RowSumError("A", _, _)))

  // 12. Missing probability block & duplicate probability block
  let missing_prob =
    #|network g {}
    #|variable A { type discrete [ 2 ] { t, f }; }
    #|variable B { type discrete [ 2 ] { t, f }; }
    #|probability ( A ) { table 0.5, 0.5; }
  assert_eq(@model.parse_bif(missing_prob), Err(MissingProbability("B")))

  let dup_prob =
    #|network g {}
    #|variable A { type discrete [ 2 ] { t, f }; }
    #|probability ( A ) { table 0.5, 0.5; }
    #|probability ( A ) { table 0.5, 0.5; }
  assert_eq(@model.parse_bif(dup_prob), Err(DuplicateProbability("A")))

  // 13. Unterminated block comment
  assert_true(@model.parse_bif("/* oops") is Err(LexError(_)))
}

///|
test "evidence parsing: key=val, special state with >=, json, and error cases" {
  let bif =
    #|network g {}
    #|variable X { type discrete [ 2 ] { <7.5, >=7.5 }; }
    #|variable Y { type discrete [ 2 ] { T, F }; }
    #|probability ( X ) { table 0.5, 0.5; }
    #|probability ( Y | X ) { (<7.5) 0.2, 0.8; (>=7.5) 0.9, 0.1; }
  let net = match @model.parse_bif(bif) {
    Ok(n) => n
    Err(e) => fail(e.message())
  }
  assert_eq(@model.parse_evidence(net, ""), Ok(Map([])))
  assert_eq(
    @model.parse_evidence(net, "X=>=7.5, Y=T"),
    Ok({ "X": ">=7.5", "Y": "T" }),
  )
  assert_eq(
    @model.parse_evidence(net, "{\"X\": \"<7.5\", \"Y\": \"F\"}"),
    Ok({ "X": "<7.5", "Y": "F" }),
  )
  assert_eq(@model.parse_evidence(net, "Z=T"), Err(UnknownVariable("Z")))
  assert_eq(
    @model.parse_evidence(net, "Y=Maybe"),
    Err(UnknownState("Y", "Maybe")),
  )
  assert_eq(
    @model.parse_evidence(net, "Y=T, Y=F"),
    Err(ConflictingEvidence("Y", "T", "F")),
  )
  assert_eq(
    @model.parse_evidence(net, "{\"Y\": \"T\", \"Y\": \"F\"}"),
    Err(ConflictingEvidence("Y", "T", "F")),
  )
  // Idempotent duplicate same state is fine
  assert_eq(@model.parse_evidence(net, "Y=T, Y=T"), Ok({ "Y": "T" }))
}
