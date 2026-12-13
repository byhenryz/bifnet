///|
pub fn infer_ready() -> Bool {
  @graph.graph_ready() && @model.version().length() > 0 && @math.ln(1.0) == 0.0
}
