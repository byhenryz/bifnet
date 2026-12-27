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
  #|probability ( J | A ) { (T) 0.9, 0.1; (F) 0.05, 0.95; }
  #|probability ( M | A ) { (T) 0.7, 0.3; (F) 0.01, 0.99; }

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
test "R2 burglary-alarm d-separation and markov blanket" {
  let net = parse_ok(burglary_bif)

  // B _|_ E | {} => true
  let r1 = @graph.d_separated(net, ["B"], ["E"], []).unwrap()
  assert_true(r1.independent)
  assert_eq(r1.witness, None)

  // B _|_ E | {A} => false, witness B -> A <- E
  let r2 = @graph.d_separated(net, ["B"], ["E"], ["A"]).unwrap()
  assert_false(r2.independent)
  let w2 = r2.witness.unwrap()
  assert_eq(w2.format(), "B -> A <- E")
  assert_eq(@graph.verify_active_trail(net, ["B"], ["E"], ["A"], w2), Ok(()))

  // B _|_ E | {J} => false (collider descendant J opens A), witness B -> A <- E
  let r3 = @graph.d_separated(net, ["B"], ["E"], ["J"]).unwrap()
  assert_false(r3.independent)
  let w3 = r3.witness.unwrap()
  assert_eq(w3.format(), "B -> A <- E")
  assert_eq(@graph.verify_active_trail(net, ["B"], ["E"], ["J"], w3), Ok(()))

  // J _|_ M | {A} => true (fork blocked)
  let r4 = @graph.d_separated(net, ["J"], ["M"], ["A"]).unwrap()
  assert_true(r4.independent)

  // J _|_ M | {} => false (fork open: J <- A -> M)
  let r5 = @graph.d_separated(net, ["J"], ["M"], []).unwrap()
  assert_false(r5.independent)
  assert_eq(r5.witness.unwrap().format(), "J <- A -> M")

  // B _|_ J | {} => false (chain open: B -> A -> J)
  let r6 = @graph.d_separated(net, ["B"], ["J"], []).unwrap()
  assert_false(r6.independent)
  assert_eq(r6.witness.unwrap().format(), "B -> A -> J")

  // B _|_ J | {A} => true (chain blocked)
  let r7 = @graph.d_separated(net, ["B"], ["J"], ["A"]).unwrap()
  assert_true(r7.independent)

  // Markov blankets
  assert_eq(@graph.markov_blanket(net, "A"), Ok(["B", "E", "J", "M"]))
  assert_eq(@graph.markov_blanket(net, "B"), Ok(["A", "E"]))
  assert_eq(@graph.markov_blanket(net, "E"), Ok(["A", "B"]))
  assert_eq(@graph.markov_blanket(net, "J"), Ok(["A"]))
  assert_eq(@graph.markov_blanket(net, "M"), Ok(["A"]))
}

///|
test "R2 asia d-separation, multi-node queries, overlap, and markov blanket" {
  let net = parse_ok(asia_bif)

  // asia _|_ smoke | {} => true
  assert_true(
    @graph.d_separated(net, ["asia"], ["smoke"], []).unwrap().independent,
  )

  // asia _|_ smoke | {dysp} => false (dysp opens collider either & dysp; shortest trail:
  // asia -> tub -> either -> dysp <- bronc <- smoke (5 hops) vs
  // asia -> tub -> either <- lung <- smoke (4 hops)!)
  let r_dysp = @graph.d_separated(net, ["asia"], ["smoke"], ["dysp"]).unwrap()
  assert_false(r_dysp.independent)
  let w_dysp = r_dysp.witness.unwrap()
  assert_eq(w_dysp.format(), "asia -> tub -> either <- lung <- smoke")
  assert_eq(
    @graph.verify_active_trail(net, ["asia"], ["smoke"], ["dysp"], w_dysp),
    Ok(()),
  )

  // lung _|_ tub | {xray} => false (xray is descendant of collider either)
  let r_xray = @graph.d_separated(net, ["lung"], ["tub"], ["xray"]).unwrap()
  assert_false(r_xray.independent)
  assert_eq(r_xray.witness.unwrap().format(), "lung -> either <- tub")

  // asia _|_ xray | {either} => true
  assert_true(
    @graph.d_separated(net, ["asia"], ["xray"], ["either"]).unwrap().independent,
  )

  // Multi-node sets: {asia, tub} _|_ {bronc, smoke} | {} => true
  assert_true(
    @graph.d_separated(net, ["asia", "tub"], ["bronc", "smoke"], []).unwrap().independent,
  )

  // Intersecting X and Y not in Z => length-0 witness (lex smallest)
  let r_ov = @graph.d_separated(net, ["xray", "tub"], ["tub", "asia"], []).unwrap()
  assert_false(r_ov.independent)
  assert_eq(r_ov.witness.unwrap(), { nodes: ["tub"], edges: [], })

  // Intersecting X and Y in Z => conditioned node cannot be endpoint
  let r_ov_z = @graph.d_separated(net, ["tub"], ["tub"], ["tub"]).unwrap()
  assert_true(r_ov_z.independent)

  // Markov blanket of either: parents {lung, tub}, children {dysp, xray}, co-parent of dysp {bronc}
  assert_eq(
    @graph.markov_blanket(net, "either"),
    Ok(["bronc", "dysp", "lung", "tub", "xray"]),
  )
}

///|
test "independent verify_active_trail rejects tampered and non-simple trails" {
  let net = parse_ok(burglary_bif)

  // Blocked collider (A not in Z, no descendant in Z)
  assert_eq(
    @graph.verify_active_trail(net, ["B"], ["E"], [], {
      nodes: ["B", "A", "E"],
      edges: [Forward, Backward],
    }),
    Err(BlockedCollider("A")),
  )

  // Blocked non-collider (A in Z for fork J <- A -> M)
  assert_eq(
    @graph.verify_active_trail(net, ["J"], ["M"], ["A"], {
      nodes: ["J", "A", "M"],
      edges: [Backward, Forward],
    }),
    Err(BlockedNonCollider("A")),
  )

  // Wrong edge direction
  assert_eq(
    @graph.verify_active_trail(net, ["B"], ["J"], [], {
      nodes: ["B", "A", "J"],
      edges: [Backward, Forward],
    }),
    Err(MissingEdge("B", Backward, "A")),
  )

  // Repeated node (non-simple path)
  assert_eq(
    @graph.verify_active_trail(net, ["B"], ["J"], ["A"], {
      nodes: ["B", "A", "E", "A", "J"],
      edges: [Forward, Backward, Forward, Forward],
    }),
    Err(RepeatedNode("A")),
  )
}

///|
test "R4 moralization, min-fill triangulation, junction forest and RIP" {
  // 1. Burglary-Alarm: moral edges connect (B, E) -> cliques {A,B,E}, {A,J}, {A,M}, treewidth 2
  let burg = parse_ok(burglary_bif)
  let jt_burg = @graph.build_junction_tree(burg)
  assert_eq(jt_burg.treewidth_upper, 2)
  assert_eq(jt_burg.components.length(), 1)
  assert_eq(jt_burg.cliques.length(), 3)
  assert_eq(@graph.verify_rip(jt_burg, burg.num_vars()), Ok(()))

  // 2. Asia: treewidth 2, single component, RIP holds
  let asia = parse_ok(asia_bif)
  let jt_asia = @graph.build_junction_tree(asia)
  assert_eq(jt_asia.treewidth_upper, 2)
  assert_eq(jt_asia.components.length(), 1)
  assert_eq(@graph.verify_rip(jt_asia, asia.num_vars()), Ok(()))

  // 3. 4-node diamond: A -> B, A -> C, B -> D, C -> D
  // Moralizing adds edge (B, C), so maximal cliques are {A, B, C} and {B, C, D}, treewidth = 2.
  let diamond_bif =
    #|network diamond {}
    #|variable A { type discrete [ 2 ] { t, f }; }
    #|variable B { type discrete [ 2 ] { t, f }; }
    #|variable C { type discrete [ 2 ] { t, f }; }
    #|variable D { type discrete [ 2 ] { t, f }; }
    #|probability ( A ) { table 0.5, 0.5; }
    #|probability ( B | A ) { (t) 0.8, 0.2; (f) 0.2, 0.8; }
    #|probability ( C | A ) { (t) 0.7, 0.3; (f) 0.3, 0.7; }
    #|probability ( D | B, C ) {
    #|  (t, t) 0.9, 0.1; (t, f) 0.6, 0.4; (f, t) 0.5, 0.5; (f, f) 0.1, 0.9;
    #|}
  let diamond = parse_ok(diamond_bif)
  let jt_dia = @graph.build_junction_tree(diamond)
  assert_eq(jt_dia.treewidth_upper, 2)
  assert_eq(jt_dia.cliques.length(), 2)
  assert_eq(jt_dia.edges.length(), 1)
  assert_eq(jt_dia.edges[0].sepset.length(), 2)
  assert_eq(@graph.verify_rip(jt_dia, diamond.num_vars()), Ok(()))

  // 4. Disconnected 3-component forest: (X1 -> X2), (Y1 -> Y2), (Z)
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
    #|probability ( Z ) { table 0.5, 0.5; }
  let forest = parse_ok(forest_bif)
  let jt_forest = @graph.build_junction_tree(forest)
  assert_eq(jt_forest.components.length(), 3)
  assert_eq(jt_forest.cliques.length(), 3)
  assert_eq(jt_forest.edges.length(), 0)
  assert_eq(jt_forest.treewidth_upper, 1)
  assert_eq(@graph.verify_rip(jt_forest, forest.num_vars()), Ok(()))
}
