///|
fn main {
  let _ = @env.args()
  let _ = @model.version()
  let _ = @graph.graph_ready()
  let _ = @infer.infer_ready()
  let _ = @io.io_ready()
  let _ = read_ffi
  let _ = check_ffi
  let _ = write_atomic_ffi
  let _ = exit_process
  write_console("bifnet\n") |> ignore
}
