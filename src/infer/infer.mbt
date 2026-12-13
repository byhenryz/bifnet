///|
pub fn infer_ready() -> Bool {
  true
}

///|
pub let default_max_table_size : Int = 1_000_000

///|
pub let bruteforce_state_limit : Int = 65_536

///|
pub(all) enum InferError {
  ModelErr(@model.ModelError)
  ImpossibleEvidence(String)
  TreewidthLimitExceeded(Int, Int)
  InvalidLimit(Int)
} derive(Eq, Debug)

///|
pub fn InferError::message(self : InferError) -> String {
  match self {
    ModelErr(e) => e.message()
    ImpossibleEvidence(msg) => "impossible evidence (P(E) = 0): " + msg
    TreewidthLimitExceeded(actual, limit) =>
      "treewidth/table limit exceeded: required " +
      actual.to_string() +
      " entries, limit is " +
      limit.to_string()
    InvalidLimit(limit) =>
      "invalid max_table limit: " + limit.to_string() + " (must be >= 1)"
  }
}

///|
pub(all) struct Marginal {
  variable : String
  states : Array[String]
  probs : Array[Double]
} derive(Eq, Debug)

///|
pub(all) struct InferReport {
  method_name : String
  evidence : Map[String, String]
  log_evidence : Double
  evidence_prob : Double
  marginals : Array[Marginal]
} derive(Eq, Debug)

///|
pub(all) struct MpeReport {
  evidence : Map[String, String]
  assignment : Map[String, String]
  log_joint : Double
  joint_prob : Double
  log_evidence : Double
  cond_prob : Double
} derive(Eq, Debug)

///|
pub(all) struct VerifyResult {
  passed : Bool
  max_abs_error : Double
  reason : String
} derive(Eq, Debug)

///|
pub(all) struct JtDiagnostics {
  clique_count : Int
  component_count : Int
  treewidth_upper : Int
  rip_ok : Bool
  max_cross_clique_diff : Double
  log_evidence : Double
} derive(Eq, Debug)

///|
fn resolve_query_ids(
  net : @model.BayesNet,
  queries : Array[String],
) -> Result[Array[Int], InferError] {
  if queries.is_empty() {
    return Ok(Array::makei(net.num_vars(), i => i))
  }
  let seen : Map[Int, Bool] = Map([])
  let out : Array[Int] = []
  for name in queries {
    let id = match net.var_id(name) {
      Some(v) => v
      None => return Err(ModelErr(@model.UnknownVariable(name)))
    }
    if !seen.contains(id) {
      seen[id] = true
      out.push(id)
    }
  }
  Ok(out)
}

///|
fn copy_string_map(src : Map[String, String]) -> Map[String, String] {
  let out : Map[String, String] = Map([])
  for k, v in src {
    out[k] = v
  }
  out
}

///|
fn clamp_unit(x : Double) -> Double {
  if x < 0.0 {
    0.0
  } else if x > 1.0 {
    1.0
  } else {
    x
  }
}
