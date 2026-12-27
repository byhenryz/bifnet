///|
#derive(Eq, Debug)
pub(all) struct CliqueEdge {
  u : Int32
  v : Int32
  sepset : Array[Int32]
}

///|
#derive(Eq, Debug)
pub(all) struct JunctionTreeStructure {
  /// Maximal cliques; each clique's variable IDs are sorted ascending.
  cliques : Array[Array[Int32]]
  /// Maximum spanning forest edges (sepset non-empty).
  edges : Array[CliqueEdge]
  /// Adjacency list over cliques: neighbors[c] holds `(neighbor_clique, edge_index)`.
  neighbors : Array[Array[(Int32, Int32)]]
  /// Connected components of cliques (supports disconnected Bayesian networks as a forest).
  components : Array[Array[Int32]]
  /// Min-Fill elimination order used during triangulation.
  elim_order : Array[Int32]
  /// Upper bound on treewidth = max_clique_size - 1.
  treewidth_upper : Int32
}

///|
/// Build the undirected moral graph of `net` as an `n x n` adjacency matrix.
pub fn moral_graph(net : @model.BayesNet) -> Array[Array[Bool]] {
  let n = net.num_vars()
  let adj : Array[Array[Bool]] = Array::makei(n, _ => Array::make(n, false))
  for child = 0; child < n; child = child + 1 {
    let parents = net.cpts[child].parents
    for p in parents {
      adj[child][p] = true
      adj[p][child] = true
    }
    for i = 0; i < parents.length(); i = i + 1 {
      for j = i + 1; j < parents.length(); j = j + 1 {
        let a = parents[i]
        let b = parents[j]
        adj[a][b] = true
        adj[b][a] = true
      }
    }
  }
  adj
}

///|
/// Compute deterministic Min-Fill elimination order over `targets` on undirected graph `adj`.
/// Tie-break: fewest fill edges -> fewest active neighbors -> lexicographically smallest name.
/// Returns `(elimination_order, elimination_cliques)` where each clique is sorted by var_id ascending.
pub fn min_fill_eliminate(
  names : Array[String],
  adj : Array[Array[Bool]],
  targets : Array[Int32],
) -> (Array[Int32], Array[Array[Int32]]) {
  let n = names.length()
  let work : Array[Array[Bool]] = Array::makei(n, i => adj[i].copy())
  let eliminated : Array[Bool] = Array::make(n, false)
  let remaining : Array[Int32] = targets.copy()
  let order : Array[Int32] = []
  let cliques : Array[Array[Int32]] = []

  while !remaining.is_empty() {
    let mut best_pos = 0
    let mut best_fill = 2147483647
    let mut best_deg = 2147483647
    let mut best_name = ""

    for pos = 0; pos < remaining.length(); pos = pos + 1 {
      let v = remaining[pos]
      let nbrs : Array[Int32] = []
      for u = 0; u < n; u = u + 1 {
        if !eliminated[u] && u != v && work[v][u] {
          nbrs.push(u)
        }
      }
      let deg = nbrs.length()
      let mut fill = 0
      for i = 0; i < deg; i = i + 1 {
        for j = i + 1; j < deg; j = j + 1 {
          if !work[nbrs[i]][nbrs[j]] {
            fill = fill + 1
          }
        }
      }
      let v_name = names[v]
      let better = if pos == 0 {
        true
      } else if fill != best_fill {
        fill < best_fill
      } else if deg != best_deg {
        deg < best_deg
      } else {
        @model.lex_compare(v_name, best_name) < 0
      }
      if better {
        best_pos = pos
        best_fill = fill
        best_deg = deg
        best_name = v_name
      }
    }

    let chosen = remaining.remove(best_pos)
    let clique : Array[Int32] = [chosen]
    let nbrs : Array[Int32] = []
    for u = 0; u < n; u = u + 1 {
      if !eliminated[u] && u != chosen && work[chosen][u] {
        nbrs.push(u)
        clique.push(u)
      }
    }
    clique.sort()
    cliques.push(clique)
    order.push(chosen)

    // Add fill edges among active neighbors of `chosen`.
    for i = 0; i < nbrs.length(); i = i + 1 {
      for j = i + 1; j < nbrs.length(); j = j + 1 {
        let a = nbrs[i]
        let b = nbrs[j]
        work[a][b] = true
        work[b][a] = true
      }
    }
    eliminated[chosen] = true
  }

  (order, cliques)
}

///|
fn is_subset_sorted(small : Array[Int32], big : Array[Int32]) -> Bool {
  if small.length() > big.length() {
    return false
  }
  let mut i = 0
  let mut j = 0
  while i < small.length() && j < big.length() {
    if small[i] == big[j] {
      i = i + 1
      j = j + 1
    } else if small[i] > big[j] {
      j = j + 1
    } else {
      return false
    }
  }
  i == small.length()
}

///|
fn intersect_sorted(a : Array[Int32], b : Array[Int32]) -> Array[Int32] {
  let out : Array[Int32] = []
  let mut i = 0
  let mut j = 0
  while i < a.length() && j < b.length() {
    if a[i] == b[j] {
      out.push(a[i])
      i = i + 1
      j = j + 1
    } else if a[i] < b[j] {
      i = i + 1
    } else {
      j = j + 1
    }
  }
  out
}

///|
fn compare_clique_lex(
  net : @model.BayesNet,
  a : Array[Int32],
  b : Array[Int32],
) -> Int32 {
  let na = a.map(id => net.vars[id].name)
  let nb = b.map(id => net.vars[id].name)
  na.sort_by((x, y) => @model.lex_compare(x, y))
  nb.sort_by((x, y) => @model.lex_compare(x, y))
  let min_len = if na.length() < nb.length() {
    na.length()
  } else {
    nb.length()
  }
  for i = 0; i < min_len; i = i + 1 {
    let cmp = @model.lex_compare(na[i], nb[i])
    if cmp != 0 {
      return cmp
    }
  }
  if na.length() < nb.length() {
    -1
  } else if na.length() > nb.length() {
    1
  } else {
    0
  }
}

///|
fn uf_find(parent : Array[Int32], x : Int32) -> Int32 {
  let mut r = x
  while parent[r] != r {
    r = parent[r]
  }
  let mut cur = x
  while parent[cur] != r {
    let next = parent[cur]
    parent[cur] = r
    cur = next
  }
  r
}

///|
/// Build the Junction Tree (or Junction Forest for disconnected graphs):
/// 1. Moralize DAG;
/// 2. Triangulate via deterministic Min-Fill elimination;
/// 3. Extract maximal cliques in deterministic lexicographical order;
/// 4. Build Maximum Spanning Forest by sepset width descending (tie-break clique lex order);
/// 5. Verify Running Intersection Property (RIP).
pub fn build_junction_tree(net : @model.BayesNet) -> JunctionTreeStructure {
  let n = net.num_vars()
  let names = net.vars.map(v => v.name)
  let moral = moral_graph(net)
  let all_vars : Array[Int32] = Array::makei(n, i => i)
  let (elim_order, raw_cliques) = min_fill_eliminate(names, moral, all_vars)

  // Filter to maximal cliques (deduplicated).
  let maximal : Array[Array[Int32]] = []
  for i = 0; i < raw_cliques.length(); i = i + 1 {
    let c = raw_cliques[i]
    let mut subsumed = false
    for j = 0; j < raw_cliques.length(); j = j + 1 {
      if i == j {
        continue
      }
      let other = raw_cliques[j]
      if other.length() > c.length() && is_subset_sorted(c, other) {
        subsumed = true
        break
      }
      if other.length() == c.length() && j < i && other == c {
        subsumed = true
        break
      }
    }
    if !subsumed {
      maximal.push(c)
    }
  }

  maximal.sort_by((a, b) => compare_clique_lex(net, a, b))

  let m = maximal.length()
  let mut max_clique_size = 0
  for c in maximal {
    if c.length() > max_clique_size {
      max_clique_size = c.length()
    }
  }
  let treewidth_upper = if max_clique_size > 0 {
    max_clique_size - 1
  } else {
    0
  }

  // Candidate edges with non-empty sepset.
  let candidates : Array[CliqueEdge] = []
  for i = 0; i < m; i = i + 1 {
    for j = i + 1; j < m; j = j + 1 {
      let sep = intersect_sorted(maximal[i], maximal[j])
      if !sep.is_empty() {
        candidates.push({ u: i, v: j, sepset: sep, })
      }
    }
  }

  // Sort by sepset width descending, then u ascending, then v ascending (cliques already lex-sorted).
  candidates.sort_by((a, b) => {
    if a.sepset.length() != b.sepset.length() {
      b.sepset.length() - a.sepset.length()
    } else if a.u != b.u {
      a.u - b.u
    } else {
      a.v - b.v
    }
  })

  // Kruskal Maximum Spanning Forest.
  let uf : Array[Int32] = Array::makei(m, i => i)
  let edges : Array[CliqueEdge] = []
  let neighbors : Array[Array[(Int32, Int32)]] = Array::makei(m, _ => [])
  for cand in candidates {
    let ru = uf_find(uf, cand.u)
    let rv = uf_find(uf, cand.v)
    if ru != rv {
      uf[ru] = rv
      let edge_idx = edges.length()
      edges.push(cand)
      neighbors[cand.u].push((cand.v, edge_idx))
      neighbors[cand.v].push((cand.u, edge_idx))
    }
  }
  for c = 0; c < m; c = c + 1 {
    neighbors[c].sort_by((a, b) => a.0 - b.0)
  }

  // Extract connected components deterministically.
  let visited : Array[Bool] = Array::make(m, false)
  let components : Array[Array[Int32]] = []
  for start = 0; start < m; start = start + 1 {
    if visited[start] {
      continue
    }
    let comp : Array[Int32] = []
    let queue : Array[Int32] = [start]
    visited[start] = true
    let mut head = 0
    while head < queue.length() {
      let cur = queue[head]
      head = head + 1
      comp.push(cur)
      for nb in neighbors[cur] {
        if !visited[nb.0] {
          visited[nb.0] = true
          queue.push(nb.0)
        }
      }
    }
    comp.sort()
    components.push(comp)
  }

  let jt : JunctionTreeStructure = {
    cliques: maximal,
    edges,
    neighbors,
    components,
    elim_order,
    treewidth_upper,
  }
  match verify_rip(jt, n) {
    Ok(_) => jt
    Err(msg) => abort("internal Junction Tree RIP violation: " + msg)
  }
}

///|
fn clique_contains(clique : Array[Int32], var_id : Int32) -> Bool {
  for v in clique {
    if v == var_id {
      return true
    }
  }
  false
}

///|
/// Verify all Junction Tree / Forest invariants:
/// 1. Every forest component is a tree (acyclic, |E_comp| = |V_comp| - 1).
/// 2. Every edge sepset equals the intersection of its endpoint cliques.
/// 3. Running Intersection Property (RIP): for every variable `v in 0..num_vars-1`,
///    the set of cliques containing `v` is non-empty and induces a connected subtree.
pub fn verify_rip(
  jt : JunctionTreeStructure,
  num_vars : Int32,
) -> Result[Unit, String] {
  let m = jt.cliques.length()
  // Check edges count across forest == m - num_components.
  if jt.edges.length() + jt.components.length() != m {
    return Err("junction forest is not acyclic")
  }
  for e in jt.edges {
    let expected = intersect_sorted(jt.cliques[e.u], jt.cliques[e.v])
    if e.sepset != expected || expected.is_empty() {
      return Err("edge sepset mismatch")
    }
  }
  for v = 0; v < num_vars; v = v + 1 {
    let containing : Array[Int32] = []
    let has_v : Array[Bool] = Array::make(m, false)
    for c = 0; c < m; c = c + 1 {
      if clique_contains(jt.cliques[c], v) {
        containing.push(c)
        has_v[c] = true
      }
    }
    if containing.is_empty() {
      return Err("variable " + v.to_string() + " is not in any clique")
    }
    let visited : Array[Bool] = Array::make(m, false)
    let queue : Array[Int32] = [containing[0]]
    visited[containing[0]] = true
    let mut head = 0
    let mut count = 0
    while head < queue.length() {
      let cur = queue[head]
      head = head + 1
      count = count + 1
      for nb in jt.neighbors[cur] {
        let nxt = nb.0
        if has_v[nxt] && !visited[nxt] {
          visited[nxt] = true
          queue.push(nxt)
        }
      }
    }
    if count != containing.length() {
      return Err(
        "Running Intersection Property violated for variable " + v.to_string(),
      )
    }
  }
  Ok(())
}

///|
/// Return the upper bound on treewidth of `net` via Min-Fill triangulation.
pub fn treewidth_upper_bound(net : @model.BayesNet) -> Int32 {
  build_junction_tree(net).treewidth_upper
}
