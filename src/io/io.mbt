///|
#derive(Eq, Debug)
pub(all) enum IoError {
  JsonSyntax(String)
  InvalidSchema(String)
  ModelErr(@model.ModelError)
}

///|
pub fn IoError::message(self : IoError) -> String {
  match self {
    JsonSyntax(msg) => "JSON syntax error: " + msg
    InvalidSchema(msg) => "invalid JSON structure: " + msg
    ModelErr(e) => e.message()
  }
}

///|
/// Pure-MoonBit deterministic IEEE-754 double formatter with 14 significant digits.
/// Guarantees byte-for-byte identical decimal output across Native, JS, and Wasm-GC,
/// absorbing 1-ULP host libm/V8 differences while maintaining < 5e-14 rounding error.
pub fn format_canonical_double(x : Double) -> String {
  if !@model.is_finite(x) {
    return "null"
  }
  if x == 0.0 {
    return "0"
  }
  let neg = x < 0.0
  let mut v = if neg { -x } else { x }
  let mut exp10 = 0

  while v >= 1.0e16 {
    v = v / 1.0e16
    exp10 = exp10 + 16
  }
  while v >= 1.0e8 {
    v = v / 1.0e8
    exp10 = exp10 + 8
  }
  while v >= 1.0e4 {
    v = v / 1.0e4
    exp10 = exp10 + 4
  }
  while v >= 100.0 {
    v = v / 100.0
    exp10 = exp10 + 2
  }
  while v >= 10.0 {
    v = v / 10.0
    exp10 = exp10 + 1
  }

  while v < 1.0e-16 {
    v = v * 1.0e16
    exp10 = exp10 - 16
  }
  while v < 1.0e-8 {
    v = v * 1.0e8
    exp10 = exp10 - 8
  }
  while v < 1.0e-4 {
    v = v * 1.0e4
    exp10 = exp10 - 4
  }
  while v < 0.01 {
    v = v * 100.0
    exp10 = exp10 - 2
  }
  while v < 1.0 {
    v = v * 10.0
    exp10 = exp10 - 1
  }

  // Round to 14 significant digits (10^13 .. 10^14 - 1).
  let mut scaled = (v * 1.0e13 + 0.5).to_int64()
  if scaled >= 100_000_000_000_000L {
    scaled = 10_000_000_000_000L
    exp10 = exp10 + 1
  }
  if scaled == 0L {
    return "0"
  }

  let digits : Array[Int32] = Array::make(14, 0)
  let mut rem = scaled
  for i = 13; i >= 0; i = i - 1 {
    digits[i] = (rem % 10L).to_int()
    rem = rem / 10L
  }
  let mut sig_len = 14
  while sig_len > 1 && digits[sig_len - 1] == 0 {
    sig_len = sig_len - 1
  }

  let buf = StringBuilder::StringBuilder()
  if neg {
    buf.write_char('-')
  }
  if exp10 >= -4 && exp10 < 14 {
    if exp10 >= 0 {
      let int_digits = exp10 + 1
      let copy_int = if int_digits < sig_len { int_digits } else { sig_len }
      for i = 0; i < copy_int; i = i + 1 {
        buf.write_char(Int32::unsafe_to_char('0'.to_int() + digits[i]))
      }
      for _i = copy_int; _i < int_digits; _i = _i + 1 {
        buf.write_char('0')
      }
      if sig_len > int_digits {
        buf.write_char('.')
        for i = int_digits; i < sig_len; i = i + 1 {
          buf.write_char(Int32::unsafe_to_char('0'.to_int() + digits[i]))
        }
      }
    } else {
      buf.write_string("0.")
      let leading_zeros = -exp10 - 1
      for _i = 0; _i < leading_zeros; _i = _i + 1 {
        buf.write_char('0')
      }
      for i = 0; i < sig_len; i = i + 1 {
        buf.write_char(Int32::unsafe_to_char('0'.to_int() + digits[i]))
      }
    }
  } else {
    buf.write_char(Int32::unsafe_to_char('0'.to_int() + digits[0]))
    if sig_len > 1 {
      buf.write_char('.')
      for i = 1; i < sig_len; i = i + 1 {
        buf.write_char(Int32::unsafe_to_char('0'.to_int() + digits[i]))
      }
    }
    buf.write_char('e')
    buf.write_string(exp10.to_string())
  }
  buf.to_string()
}

///|
fn hex_digit(n : Int32) -> Char {
  if n < 10 {
    Int32::unsafe_to_char('0'.to_int() + n)
  } else {
    Int32::unsafe_to_char('a'.to_int() + (n - 10))
  }
}

///|
fn write_json_string(buf : StringBuilder, s : String) -> Unit {
  buf.write_char('"')
  for ch in s {
    let code = ch.to_int()
    if ch == '"' {
      buf.write_string("\\\"")
    } else if ch == '\\' {
      buf.write_string("\\\\")
    } else if code == 0x08 {
      buf.write_string("\\b")
    } else if code == 0x0C {
      buf.write_string("\\f")
    } else if ch == '\n' {
      buf.write_string("\\n")
    } else if ch == '\r' {
      buf.write_string("\\r")
    } else if ch == '\t' {
      buf.write_string("\\t")
    } else if code < 0x20 {
      buf.write_string("\\u00")
      buf.write_char(hex_digit((code >> 4) & 0xF))
      buf.write_char(hex_digit(code & 0xF))
    } else {
      buf.write_char(ch)
    }
  }
  buf.write_char('"')
}

///|
fn write_json_string_array(buf : StringBuilder, arr : Array[String]) -> Unit {
  buf.write_char('[')
  for i, s in arr {
    if i > 0 {
      buf.write_string(", ")
    }
    write_json_string(buf, s)
  }
  buf.write_char(']')
}

///|
fn sorted_map_keys(m : Map[String, String]) -> Array[String] {
  let keys : Array[String] = []
  for k, _v in m {
    keys.push(k)
  }
  keys.sort_by((a, b) => @model.lex_compare(a, b))
  keys
}

///|
fn write_json_string_map(buf : StringBuilder, m : Map[String, String]) -> Unit {
  let keys = sorted_map_keys(m)
  buf.write_char('{')
  for i, k in keys {
    if i > 0 {
      buf.write_string(", ")
    }
    write_json_string(buf, k)
    buf.write_string(": ")
    write_json_string(buf, m.get(k).unwrap())
  }
  buf.write_char('}')
}
