///|
/// Return the `bifnet` library version string.
pub fn version() -> String {
  @model.version()
}

///|
/// Parse and strictly validate a `.bif` discrete Bayesian network specification.
///
/// # Example
/// ```mbt check
/// test {
///   let bif =
///     #|network tiny {}
///     #|variable A { type discrete [ 2 ] { T, F }; }
///     #|variable B { type discrete [ 2 ] { T, F }; }
///     #|probability ( A ) { table 0.2, 0.8; }
///     #|probability ( B | A ) {
///     #|  (T) 0.9, 0.1;
///     #|  (F) 0.1, 0.9;
///     #|}
///   guard @bifnet.parse_bif(bif) is Ok(net) else { fail("parse_bif") }
///   inspect(net.num_vars(), content="2")
/// }
/// ```
pub fn parse_bif(input : String) -> Result[@model.BayesNet, @model.ModelError] {
  @model.parse_bif(input)
}

///|
/// Serialize a validated `BayesNet` back into canonical `.bif` text.
pub fn format_bif(net : @model.BayesNet) -> String {
  @model.format_bif(net)
}

///|
/// Automatically detect `.bif` or JSON syntax and parse into a validated `BayesNet`.
pub fn parse_model_auto(text : String) -> Result[@model.BayesNet, @io.IoError] {
  @io.parse_model_auto(text)
}

///|
/// Parse evidence assignments from key-value text (`J=T,M=T`) or JSON object.
pub fn parse_evidence(
  net : @model.BayesNet,
  text : String,
) -> Result[Map[String, String], @model.ModelError] {
  @model.parse_evidence(net, text)
}

///|
/// Test conditional independence `X ⊥ Y | given` via Bayes-Ball, returning a
/// verified shortest simple active trail witness when not d-separated.
///
/// # Example
/// ```mbt check
/// test {
///   let bif =
///     #|network collider {}
///     #|variable B { type discrete [ 2 ] { T, F }; }
///     #|variable E { type discrete [ 2 ] { T, F }; }
///     #|variable A { type discrete [ 2 ] { T, F }; }
///     #|probability ( B ) { table 0.5, 0.5; }
///     #|probability ( E ) { table 0.5, 0.5; }
///     #|probability ( A | B, E ) {
///     #|  (T, T) 0.9, 0.1;
///     #|  (T, F) 0.8, 0.2;
///     #|  (F, T) 0.7, 0.3;
///     #|  (F, F) 0.1, 0.9;
///     #|}
///   guard @bifnet.parse_bif(bif) is Ok(net) else { fail("parse") }
///   guard @bifnet.d_separated(net, ["B"], ["E"], []) is Ok(r1) else { fail("r1") }
///   inspect(r1.independent, content="true")
///   guard @bifnet.d_separated(net, ["B"], ["E"], ["A"]) is Ok(r2) else {
///     fail("r2")
///   }
///   inspect(r2.independent, content="false")
/// }
/// ```
pub fn d_separated(
  net : @model.BayesNet,
  x : Array[String],
  y : Array[String],
  given : Array[String],
) -> Result[@graph.DSepResult, @model.ModelError] {
  @graph.d_separated(net, x, y, given)
}

///|
/// Independently verify that a reported active trail is simple and unblocked.
pub fn verify_active_trail(
  net : @model.BayesNet,
  x : Array[String],
  y : Array[String],
  given : Array[String],
  trail : @graph.ActiveTrail,
) -> Result[Unit, @graph.TrailVerifyError] {
  @graph.verify_active_trail(net, x, y, given, trail)
}

///|
/// Compute the Markov blanket (parents, children, and co-parents) of a variable.
pub fn markov_blanket(
  net : @model.BayesNet,
  var_name : String,
) -> Result[Array[String], @model.ModelError] {
  @graph.markov_blanket(net, var_name)
}

///|
/// Build a Min-Fill triangulated junction tree / forest with RIP verification support.
pub fn build_junction_tree(
  net : @model.BayesNet,
) -> @graph.JunctionTreeStructure {
  @graph.build_junction_tree(net)
}

///|
/// Verify the Running Intersection Property (RIP) of a junction tree structure.
pub fn verify_rip(
  jt : @graph.JunctionTreeStructure,
  num_vars : Int32,
) -> Result[Unit, String] {
  @graph.verify_rip(jt, num_vars)
}

///|
/// Run exact posterior inference via two-pass Shafer-Shenoy junction tree calibration.
pub fn infer_jt(
  net : @model.BayesNet,
  queries : Array[String],
  evidence : Map[String, String],
  max_table~ : Int32 = @infer.default_max_table_size,
) -> Result[@infer.InferReport, @infer.InferError] {
  @infer.infer_jt(net, queries, evidence, max_table~)
}

///|
/// Run exact posterior inference via Min-Fill variable elimination.
pub fn infer_ve(
  net : @model.BayesNet,
  queries : Array[String],
  evidence : Map[String, String],
  max_table~ : Int32 = @infer.default_max_table_size,
) -> Result[@infer.InferReport, @infer.InferError] {
  @infer.infer_ve(net, queries, evidence, max_table~)
}

///|
/// Solve the Most Probable Explanation (MPE) in log space with deterministic tie-breaking.
pub fn solve_mpe(
  net : @model.BayesNet,
  evidence : Map[String, String],
  max_table~ : Int32 = @infer.default_max_table_size,
) -> Result[@infer.MpeReport, @infer.InferError] {
  @infer.solve_mpe(net, evidence, max_table~)
}

///|
/// Independently verify an inference report against brute-force joint enumeration.
pub fn verify_infer_bruteforce(
  net : @model.BayesNet,
  evidence : Map[String, String],
  report : @infer.InferReport,
  tol~ : Double = 1.0e-9,
) -> @infer.VerifyResult {
  @infer.verify_infer_bruteforce(net, evidence, report, tol~)
}

///|
/// Independently verify an MPE report against brute-force joint enumeration.
pub fn verify_mpe_bruteforce(
  net : @model.BayesNet,
  evidence : Map[String, String],
  report : @infer.MpeReport,
  tol~ : Double = 1.0e-9,
) -> @infer.VerifyResult {
  @infer.verify_mpe_bruteforce(net, evidence, report, tol~)
}

///|
/// Independently verify a d-separation report and any active trail witness.
pub fn verify_dsep_report(
  net : @model.BayesNet,
  report : @graph.DSepResult,
) -> @infer.VerifyResult {
  @infer.verify_dsep_report(net, report)
}

///|
/// Format an inference report as canonical JSON or human-readable text.
pub fn format_infer_report(
  report : @infer.InferReport,
  json~ : Bool = false,
) -> String {
  @io.format_infer_report(report, json~)
}

///|
/// Format an MPE report as canonical JSON or human-readable text.
pub fn format_mpe_report(
  report : @infer.MpeReport,
  json~ : Bool = false,
) -> String {
  @io.format_mpe_report(report, json~)
}

///|
/// Format a d-separation result as canonical JSON or human-readable text.
pub fn format_dsep_report(
  res : @graph.DSepResult,
  json~ : Bool = false,
) -> String {
  @io.format_dsep_report(res, json~)
}
