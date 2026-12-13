///|
pub fn io_ready() -> Bool {
  @infer.infer_ready() &&
  @graph.graph_ready() &&
  @model.version().length() > 0 &&
  Json::boolean(true).stringify() == "true"
}
