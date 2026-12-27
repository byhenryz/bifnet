///|
#derive(Eq, Debug)
pub(all) struct Factor {
  /// Variable IDs sorted strictly ascending.
  vars : Array[Int32]
  cards : Array[Int32]
  strides : Array[Int32]
  /// Scaled dense table entries in [0.0, 1.0] (max entry is 1.0 when `!is_zero`).
  values : Array[Double]
  /// Natural log of scale factor: true entry = values[i] * exp(log_scale).
  log_scale : Double
  is_zero : Bool
}

///|
fn checked_table_size(
  net : @model.BayesNet,
  vars : Array[Int32],
  max_table : Int32,
) -> Result[Int32, InferError] {
  if max_table < 1 {
    return Err(InvalidLimit(max_table))
  }
  let mut size = 1
  for v in vars {
    let card = net.vars[v].states.length()
    if size > max_table / card {
      let approx = if size > 2147483647 / card {
        2147483647
      } else {
        size * card
      }
      return Err(TreewidthLimitExceeded(approx, max_table))
    }
    size = size * card
  }
  Ok(size)
}

///|
fn compute_strides(cards : Array[Int32]) -> Array[Int32] {
  let m = cards.length()
  let strides : Array[Int32] = Array::make(m, 1)
  let mut s = 1
  for i = m - 1; i >= 0; i = i - 1 {
    strides[i] = s
    s = s * cards[i]
  }
  strides
}

///|
fn make_scaled_factor(
  net : @model.BayesNet,
  vars : Array[Int32],
  raw_values : Array[Double],
  init_log_scale : Double,
) -> Factor {
  let cards = vars.map(v => net.vars[v].states.length())
  let strides = compute_strides(cards)
  let mut max_val = 0.0
  for v in raw_values {
    if v > max_val {
      max_val = v
    }
  }
  if max_val <= 0.0 || !@model.is_finite(max_val) {
    let zeros : Array[Double] = Array::make(raw_values.length(), 0.0)
    return {
      vars,
      cards,
      strides,
      values: zeros,
      log_scale: 0.0,
      is_zero: true,
    }
  }
  let mut log_scale = init_log_scale
  if max_val != 1.0 {
    let inv = 1.0 / max_val
    for i = 0; i < raw_values.length(); i = i + 1 {
      raw_values[i] = raw_values[i] * inv
    }
    log_scale = log_scale + @math.ln(max_val)
  }
  { vars, cards, strides, values: raw_values, log_scale, is_zero: false, }
}

///|
fn factor_ones(
  net : @model.BayesNet,
  vars : Array[Int32],
  max_table : Int32,
) -> Result[Factor, InferError] {
  let size = match checked_table_size(net, vars, max_table) {
    Ok(s) => s
    Err(e) => return Err(e)
  }
  let cards = vars.map(v => net.vars[v].states.length())
  let strides = compute_strides(cards)
  let values : Array[Double] = Array::make(size, 1.0)
  Ok({
    vars: vars.copy(),
    cards,
    strides,
    values,
    log_scale: 0.0,
    is_zero: false,
  })
}

///|
/// Build a Factor from CPT of `var_id`, optionally slicing out variables in `ev_map`.
fn factor_from_cpt(
  net : @model.BayesNet,
  var_id : Int32,
  ev_map : Map[Int32, Int32],
  slice_evidence : Bool,
  max_table : Int32,
) -> Result[Factor, InferError] {
  let cpt = net.cpts[var_id]
  let orig_vars : Array[Int32] = cpt.parents.copy()
  orig_vars.push(cpt.child)
  let k = orig_vars.length()
  let orig_cards = orig_vars.map(v => net.vars[v].states.length())
  let orig_strides = compute_strides(orig_cards)

  let out_vars : Array[Int32] = []
  let mut fixed_offset = 0
  for i = 0; i < k; i = i + 1 {
    let v = orig_vars[i]
    if slice_evidence {
      match ev_map.get(v) {
        Some(obs) => fixed_offset = fixed_offset + obs * orig_strides[i]
        None => out_vars.push(v)
      }
    } else {
      out_vars.push(v)
    }
  }
  out_vars.sort()
  let out_size = match checked_table_size(net, out_vars, max_table) {
    Ok(s) => s
    Err(e) => return Err(e)
  }
  let m = out_vars.length()
  let out_cards = out_vars.map(v => net.vars[v].states.length())
  let axis_orig_stride : Array[Int32] = Array::make(m, 0)
  for pos = 0; pos < m; pos = pos + 1 {
    let target_v = out_vars[pos]
    for i = 0; i < k; i = i + 1 {
      if orig_vars[i] == target_v {
        axis_orig_stride[pos] = orig_strides[i]
        break
      }
    }
  }

  let out_vals : Array[Double] = Array::make(out_size, 0.0)
  let coords : Array[Int32] = Array::make(m, 0)
  let mut cpt_idx = fixed_offset
  for out_idx = 0; out_idx < out_size; out_idx = out_idx + 1 {
    out_vals[out_idx] = cpt.table[cpt_idx]
    let mut pos = m - 1
    while pos >= 0 {
      coords[pos] = coords[pos] + 1
      cpt_idx = cpt_idx + axis_orig_stride[pos]
      if coords[pos] < out_cards[pos] {
        break
      }
      cpt_idx = cpt_idx - out_cards[pos] * axis_orig_stride[pos]
      coords[pos] = 0
      pos = pos - 1
    }
  }

  Ok(make_scaled_factor(net, out_vars, out_vals, 0.0))
}

///|
fn union_sorted(a : Array[Int32], b : Array[Int32]) -> Array[Int32] {
  let out : Array[Int32] = []
  let mut i = 0
  let mut j = 0
  while i < a.length() && j < b.length() {
    if a[i] == b[j] {
      out.push(a[i])
      i = i + 1
      j = j + 1
    } else if a[i] < b[j] {
      out.push(a[i])
      i = i + 1
    } else {
      out.push(b[j])
      j = j + 1
    }
  }
  while i < a.length() {
    out.push(a[i])
    i = i + 1
  }
  while j < b.length() {
    out.push(b[j])
    j = j + 1
  }
  out
}

///|
fn factor_multiply(
  net : @model.BayesNet,
  a : Factor,
  b : Factor,
  max_table : Int32,
) -> Result[Factor, InferError] {
  let out_vars = union_sorted(a.vars, b.vars)
  let out_size = match checked_table_size(net, out_vars, max_table) {
    Ok(s) => s
    Err(e) => return Err(e)
  }
  let m = out_vars.length()
  let out_cards = out_vars.map(v => net.vars[v].states.length())
  if a.is_zero || b.is_zero {
    let strides = compute_strides(out_cards)
    return Ok({
      vars: out_vars,
      cards: out_cards,
      strides,
      values: Array::make(out_size, 0.0),
      log_scale: 0.0,
      is_zero: true,
    })
  }

  let stride_a : Array[Int32] = Array::make(m, 0)
  let stride_b : Array[Int32] = Array::make(m, 0)
  let mut ia = 0
  let mut ib = 0
  for pos = 0; pos < m; pos = pos + 1 {
    let v = out_vars[pos]
    if ia < a.vars.length() && a.vars[ia] == v {
      stride_a[pos] = a.strides[ia]
      ia = ia + 1
    }
    if ib < b.vars.length() && b.vars[ib] == v {
      stride_b[pos] = b.strides[ib]
      ib = ib + 1
    }
  }

  let out_vals : Array[Double] = Array::make(out_size, 0.0)
  let coords : Array[Int32] = Array::make(m, 0)
  let mut idx_a = 0
  let mut idx_b = 0
  for out_idx = 0; out_idx < out_size; out_idx = out_idx + 1 {
    out_vals[out_idx] = a.values[idx_a] * b.values[idx_b]
    let mut pos = m - 1
    while pos >= 0 {
      coords[pos] = coords[pos] + 1
      idx_a = idx_a + stride_a[pos]
      idx_b = idx_b + stride_b[pos]
      if coords[pos] < out_cards[pos] {
        break
      }
      idx_a = idx_a - out_cards[pos] * stride_a[pos]
      idx_b = idx_b - out_cards[pos] * stride_b[pos]
      coords[pos] = 0
      pos = pos - 1
    }
  }

  Ok(make_scaled_factor(net, out_vars, out_vals, a.log_scale + b.log_scale))
}

///|
/// Sum out all variables not in `keep_vars` (where `keep_vars` is a sorted subset of `f.vars`).
fn factor_marginalize_to(
  net : @model.BayesNet,
  f : Factor,
  keep_vars : Array[Int32],
) -> Factor {
  let out_cards = keep_vars.map(v => net.vars[v].states.length())
  let out_strides = compute_strides(out_cards)
  let mut out_size = 1
  for c in out_cards {
    out_size = out_size * c
  }
  if f.is_zero {
    return {
      vars: keep_vars.copy(),
      cards: out_cards,
      strides: out_strides,
      values: Array::make(out_size, 0.0),
      log_scale: 0.0,
      is_zero: true,
    }
  }

  let m = f.vars.length()
  let out_stride_for_f : Array[Int32] = Array::make(m, 0)
  let mut ik = 0
  for pos = 0; pos < m; pos = pos + 1 {
    if ik < keep_vars.length() && keep_vars[ik] == f.vars[pos] {
      out_stride_for_f[pos] = out_strides[ik]
      ik = ik + 1
    }
  }

  let out_vals : Array[Double] = Array::make(out_size, 0.0)
  let coords : Array[Int32] = Array::make(m, 0)
  let mut out_idx = 0
  for f_idx = 0; f_idx < f.values.length(); f_idx = f_idx + 1 {
    out_vals[out_idx] = out_vals[out_idx] + f.values[f_idx]
    let mut pos = m - 1
    while pos >= 0 {
      coords[pos] = coords[pos] + 1
      out_idx = out_idx + out_stride_for_f[pos]
      if coords[pos] < f.cards[pos] {
        break
      }
      out_idx = out_idx - f.cards[pos] * out_stride_for_f[pos]
      coords[pos] = 0
      pos = pos - 1
    }
  }

  make_scaled_factor(net, keep_vars.copy(), out_vals, f.log_scale)
}

///|
fn factor_sum_out_var(
  net : @model.BayesNet,
  f : Factor,
  elim : Int32,
) -> Factor {
  let keep : Array[Int32] = []
  for v in f.vars {
    if v != elim {
      keep.push(v)
    }
  }
  factor_marginalize_to(net, f, keep)
}

///|
fn factor_contains_var(f : Factor, target : Int32) -> Bool {
  for v in f.vars {
    if v == target {
      return true
    }
  }
  false
}

///|
fn factor_scalar_log(f : Factor) -> Double? {
  if f.is_zero || f.values.length() != 1 || f.values[0] <= 0.0 {
    None
  } else {
    Some(f.log_scale + @math.ln(f.values[0]))
  }
}

///|
/// Apply evidence indicator `I(var_id == obs_state)` directly to factor `f` (zeroing non-matching rows).
fn factor_apply_indicator(
  net : @model.BayesNet,
  f : Factor,
  var_id : Int32,
  obs_state : Int32,
) -> Factor {
  let mut target_pos = -1
  for pos = 0; pos < f.vars.length(); pos = pos + 1 {
    if f.vars[pos] == var_id {
      target_pos = pos
      break
    }
  }
  if target_pos < 0 || f.is_zero {
    return f
  }
  let m = f.vars.length()
  let vals = f.values.copy()
  let coords : Array[Int32] = Array::make(m, 0)
  for idx = 0; idx < vals.length(); idx = idx + 1 {
    if coords[target_pos] != obs_state {
      vals[idx] = 0.0
    }
    let mut pos = m - 1
    while pos >= 0 {
      coords[pos] = coords[pos] + 1
      if coords[pos] < f.cards[pos] {
        break
      }
      coords[pos] = 0
      pos = pos - 1
    }
  }
  make_scaled_factor(net, f.vars.copy(), vals, f.log_scale)
}

///|
fn factor_normalize_univariate(f : Factor) -> Array[Double]? {
  if f.is_zero {
    return None
  }
  let mut sum = 0.0
  for v in f.values {
    sum = sum + v
  }
  if sum <= 0.0 || !@model.is_finite(sum) {
    return None
  }
  let out : Array[Double] = Array::make(f.values.length(), 0.0)
  for i = 0; i < f.values.length(); i = i + 1 {
    out[i] = f.values[i] / sum
  }
  Some(out)
}
