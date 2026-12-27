///|
#derive(Eq, Debug)
pub(all) enum EdgeDir {
  Forward
  Backward
}

///|
#derive(Eq, Debug)
pub(all) struct ActiveTrail {
  nodes : Array[String]
  edges : Array[EdgeDir]
}

///|
pub fn ActiveTrail::format(self : ActiveTrail) -> String {
  if self.nodes.is_empty() {
    return ""
  }
  let buf = StringBuilder::StringBuilder()
  buf.write_string(self.nodes[0])
  for i = 0; i < self.edges.length(); i = i + 1 {
    match self.edges[i] {
      Forward => buf.write_string(" -> ")
      Backward => buf.write_string(" <- ")
    }
    if i + 1 < self.nodes.length() {
      buf.write_string(self.nodes[i + 1])
    }
  }
  buf.to_string()
}

///|
#derive(Eq, Debug)
pub(all) struct DSepResult {
  x : Array[String]
  y : Array[String]
  given : Array[String]
  independent : Bool
  witness : ActiveTrail?
}

///|
#derive(Eq, Debug)
pub(all) enum TrailVerifyError {
  UnknownVariable(String)
  EmptyTrail
  EdgeCountMismatch(Int32, Int32)
  InvalidStart(String)
  InvalidEnd(String)
  RepeatedNode(String)
  MissingEdge(String, EdgeDir, String)
  BlockedNonCollider(String)
  BlockedCollider(String)
}

///|
pub fn TrailVerifyError::message(self : TrailVerifyError) -> String {
  match self {
    UnknownVariable(name) => "unknown variable in trail check: " + name
    EmptyTrail => "active trail cannot be empty"
    EdgeCountMismatch(nodes, edges) =>
      "trail edge count mismatch: " +
      nodes.to_string() +
      " nodes vs " +
      edges.to_string() +
      " edges"
    InvalidStart(name) => "trail start '" + name + "' is not in X \\ Z"
    InvalidEnd(name) => "trail end '" + name + "' is not in Y \\ Z"
    RepeatedNode(name) => "trail is not simple: repeated node '" + name + "'"
    MissingEdge(u, dir, v) => {
      let arrow = match dir {
        Forward => " -> "
        Backward => " <- "
      }
      "edge '" + u + arrow + v + "' does not exist in DAG"
    }
    BlockedNonCollider(name) =>
      "non-collider '" + name + "' is conditioned on (in Z)"
    BlockedCollider(name) => "collider '" + name + "' has no descendant in Z"
  }
}

///|
/// Precompute `has_desc_in_z[v] = (v in Z or v has a directed descendant in Z)`
/// using reverse BFS along parent pointers.
pub fn compute_has_desc_in_z(
  net : @model.BayesNet,
  z_ids : Array[Int32],
) -> Array[Bool] {
  let n = net.num_vars()
  let has_desc : Array[Bool] = Array::make(n, false)
  let queue : Array[Int32] = []
  for z in z_ids {
    if z >= 0 && z < n && !has_desc[z] {
      has_desc[z] = true
      queue.push(z)
    }
  }
  let mut head = 0
  while head < queue.length() {
    let u = queue[head]
    head = head + 1
    for p in net.cpts[u].parents {
      if !has_desc[p] {
        has_desc[p] = true
        queue.push(p)
      }
    }
  }
  has_desc
}

///|
fn resolve_var_set(
  net : @model.BayesNet,
  names : Array[String],
) -> Result[(Array[Int32], Array[String]), @model.ModelError] {
  let seen : Map[Int32, Bool] = Map([])
  let ids : Array[Int32] = []
  for name in names {
    let id = match net.var_id(name) {
      Some(v) => v
      None => return Err(@model.UnknownVariable(name))
    }
    if !seen.contains(id) {
      seen[id] = true
      ids.push(id)
    }
  }
  ids.sort_by((a, b) => @model.lex_compare(net.vars[a].name, net.vars[b].name))
  let sorted_names = ids.map(id => net.vars[id].name)
  Ok((ids, sorted_names))
}

///|
priv struct BfsState {
  var_id : Int32
  /// 0 = Start, 1 = FromParent (prev -> u), 2 = FromChild (prev <- u)
  incoming : Int32
  parent_idx : Int32
  via_edge : EdgeDir?
}

///|
/// Decide d-separation `X _|_ Y | Z` using Bayes-Ball level-by-level BFS.
/// When d-connected, returns the deterministic shortest simple active trail
/// (tie-broken lexicographically by node names), independently self-checked
/// by `verify_active_trail`.
pub fn d_separated(
  net : @model.BayesNet,
  x : Array[String],
  y : Array[String],
  given : Array[String],
) -> Result[DSepResult, @model.ModelError] {
  let (x_ids, x_names) = match resolve_var_set(net, x) {
    Ok(r) => r
    Err(e) => return Err(e)
  }
  let (y_ids, y_names) = match resolve_var_set(net, y) {
    Ok(r) => r
    Err(e) => return Err(e)
  }
  let (z_ids, z_names) = match resolve_var_set(net, given) {
    Ok(r) => r
    Err(e) => return Err(e)
  }

  let n = net.num_vars()
  let in_z : Array[Bool] = Array::make(n, false)
  for z in z_ids {
    in_z[z] = true
  }
  let in_y : Array[Bool] = Array::make(n, false)
  for v in y_ids {
    in_y[v] = true
  }

  // Length-0 active trail when (X \cap Y) \ Z is non-empty (pick lexicographically smallest).
  for u in x_ids {
    if in_y[u] && !in_z[u] {
      let trail : ActiveTrail = { nodes: [net.vars[u].name], edges: [], }
      if verify_active_trail(net, x_names, y_names, z_names, trail) is Err(err) {
        abort("internal Bayes-Ball error on length-0 trail: " + err.message())
      }
      return Ok({
        x: x_names,
        y: y_names,
        given: z_names,
        independent: false,
        witness: Some(trail),
      })
    }
  }

  let has_desc_in_z = compute_has_desc_in_z(net, z_ids)

  // Precompute incident neighbors per node sorted by neighbor name ascending.
  let neighbors : Array[Array[(Int32, EdgeDir)]] = Array::makei(n, _ => [])
  for u = 0; u < n; u = u + 1 {
    for c in net.children[u] {
      neighbors[u].push((c, Forward))
    }
    for p in net.cpts[u].parents {
      neighbors[u].push((p, Backward))
    }
    neighbors[u].sort_by((a, b) => {
      @model.lex_compare(net.vars[a.0].name, net.vars[b.0].name)
    })
  }

  let states : Array[BfsState] = []
  let mut current_level : Array[Int32] = []
  for u in x_ids {
    if !in_z[u] {
      let idx = states.length()
      states.push({ var_id: u, incoming: 0, parent_idx: -1, via_edge: None, })
      current_level.push(idx)
    }
  }

  let visited_from_parent : Array[Bool] = Array::make(n, false)
  let visited_from_child : Array[Bool] = Array::make(n, false)

  while !current_level.is_empty() {
    let next_level : Array[Int32] = []
    for idx in current_level {
      let st = states[idx]
      let u = st.var_id
      let prev_var = if st.parent_idx >= 0 {
        states[st.parent_idx].var_id
      } else {
        -1
      }
      for edge in neighbors[u] {
        let (v, dir) = edge
        if v == prev_var {
          continue
        }
        let allowed = match st.incoming {
          0 => true
          2 => !in_z[u]
          1 =>
            match dir {
              Forward => !in_z[u]
              Backward => has_desc_in_z[u]
            }
          _ => false
        }
        if !allowed {
          continue
        }
        let next_incoming = match dir {
          Forward => 1
          Backward => 2
        }
        if next_incoming == 1 {
          if visited_from_parent[v] {
            continue
          }
          visited_from_parent[v] = true
        } else {
          if visited_from_child[v] {
            continue
          }
          visited_from_child[v] = true
        }
        let new_idx = states.length()
        states.push({
          var_id: v,
          incoming: next_incoming,
          parent_idx: idx,
          via_edge: Some(dir),
        })
        if in_y[v] && !in_z[v] {
          let trail = reconstruct_trail(net, states, new_idx)
          if verify_active_trail(net, x_names, y_names, z_names, trail)
            is Err(err) {
            abort("internal Bayes-Ball witness error: " + err.message())
          }
          return Ok({
            x: x_names,
            y: y_names,
            given: z_names,
            independent: false,
            witness: Some(trail),
          })
        }
        next_level.push(new_idx)
      }
    }
    current_level = next_level
  }

  Ok({
    x: x_names,
    y: y_names,
    given: z_names,
    independent: true,
    witness: None,
  })
}

///|
fn reconstruct_trail(
  net : @model.BayesNet,
  states : Array[BfsState],
  end_idx : Int32,
) -> ActiveTrail {
  let rev_nodes : Array[String] = []
  let rev_edges : Array[EdgeDir] = []
  let mut cur = end_idx
  while cur >= 0 {
    let st = states[cur]
    rev_nodes.push(net.vars[st.var_id].name)
    match st.via_edge {
      Some(d) => rev_edges.push(d)
      None => ()
    }
    cur = st.parent_idx
  }
  let nodes : Array[String] = []
  for i = rev_nodes.length() - 1; i >= 0; i = i - 1 {
    nodes.push(rev_nodes[i])
  }
  let edges : Array[EdgeDir] = []
  for i = rev_edges.length() - 1; i >= 0; i = i - 1 {
    edges.push(rev_edges[i])
  }
  { nodes, edges, }
}

///|
fn has_directed_edge(net : @model.BayesNet, src : Int32, dst : Int32) -> Bool {
  for p in net.cpts[dst].parents {
    if p == src {
      return true
    }
  }
  false
}

///|
/// Independently verify that `trail` is a valid simple active trail between `x` and `y`
/// given `given` by directly checking endpoints, uniqueness, DAG edges, and every
/// internal chain/fork/collider triple against `Z` and `has_desc_in_z`.
pub fn verify_active_trail(
  net : @model.BayesNet,
  x : Array[String],
  y : Array[String],
  given : Array[String],
  trail : ActiveTrail,
) -> Result[Unit, TrailVerifyError] {
  let n = net.num_vars()
  let in_x : Array[Bool] = Array::make(n, false)
  let in_y : Array[Bool] = Array::make(n, false)
  let in_z : Array[Bool] = Array::make(n, false)
  let z_ids : Array[Int32] = []

  for name in x {
    match net.var_id(name) {
      Some(id) => in_x[id] = true
      None => return Err(UnknownVariable(name))
    }
  }
  for name in y {
    match net.var_id(name) {
      Some(id) => in_y[id] = true
      None => return Err(UnknownVariable(name))
    }
  }
  for name in given {
    match net.var_id(name) {
      Some(id) =>
        if !in_z[id] {
          in_z[id] = true
          z_ids.push(id)
        }
      None => return Err(UnknownVariable(name))
    }
  }

  if trail.nodes.is_empty() {
    return Err(EmptyTrail)
  }
  if trail.edges.length() + 1 != trail.nodes.length() {
    return Err(EdgeCountMismatch(trail.nodes.length(), trail.edges.length()))
  }

  let node_ids : Array[Int32] = []
  let seen : Array[Bool] = Array::make(n, false)
  for name in trail.nodes {
    let id = match net.var_id(name) {
      Some(v) => v
      None => return Err(UnknownVariable(name))
    }
    if seen[id] {
      return Err(RepeatedNode(name))
    }
    seen[id] = true
    node_ids.push(id)
  }

  let first = node_ids[0]
  if !in_x[first] || in_z[first] {
    return Err(InvalidStart(trail.nodes[0]))
  }
  let last = node_ids[node_ids.length() - 1]
  if !in_y[last] || in_z[last] {
    return Err(InvalidEnd(trail.nodes[trail.nodes.length() - 1]))
  }

  for i = 0; i < trail.edges.length(); i = i + 1 {
    let u = node_ids[i]
    let v = node_ids[i + 1]
    let dir = trail.edges[i]
    let exists = match dir {
      Forward => has_directed_edge(net, u, v)
      Backward => has_directed_edge(net, v, u)
    }
    if !exists {
      return Err(MissingEdge(trail.nodes[i], dir, trail.nodes[i + 1]))
    }
  }

  let has_desc_in_z = compute_has_desc_in_z(net, z_ids)
  for i = 1; i + 1 < node_ids.length(); i = i + 1 {
    let mid = node_ids[i]
    let left_dir = trail.edges[i - 1]
    let right_dir = trail.edges[i]
    let is_collider = left_dir == Forward && right_dir == Backward
    if is_collider {
      if !has_desc_in_z[mid] {
        return Err(BlockedCollider(trail.nodes[i]))
      }
    } else if in_z[mid] {
      return Err(BlockedNonCollider(trail.nodes[i]))
    }
  }

  Ok(())
}

///|
/// Return the Markov Blanket of `var_name` (parents, children, and co-parents of children),
/// sorted lexicographically by variable name.
pub fn markov_blanket(
  net : @model.BayesNet,
  var_name : String,
) -> Result[Array[String], @model.ModelError] {
  let u = match net.var_id(var_name) {
    Some(id) => id
    None => return Err(@model.UnknownVariable(var_name))
  }
  let n = net.num_vars()
  let in_mb : Array[Bool] = Array::make(n, false)
  for p in net.cpts[u].parents {
    if p != u {
      in_mb[p] = true
    }
  }
  for c in net.children[u] {
    if c != u {
      in_mb[c] = true
    }
    for coparent in net.cpts[c].parents {
      if coparent != u {
        in_mb[coparent] = true
      }
    }
  }
  let result : Array[String] = []
  for i = 0; i < n; i = i + 1 {
    if in_mb[i] {
      result.push(net.vars[i].name)
    }
  }
  result.sort_by((a, b) => @model.lex_compare(a, b))
  Ok(result)
}
