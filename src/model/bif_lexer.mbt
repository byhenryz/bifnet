///|
#derive(Eq)
priv enum TokenKind {
  LBrace
  RBrace
  LParen
  RParen
  LBracket
  RBracket
  Comma
  Semicolon
  Pipe
  Quoted(String)
  Atom(String)
  Eof
}

///|
priv struct Token {
  kind : TokenKind
  line : Int32
  col : Int32
}

///|
fn is_ws(ch : Char) -> Bool {
  ch == ' ' || ch == '\t' || ch == '\r' || ch == '\n'
}

///|
fn is_delim(ch : Char) -> Bool {
  ch == '{' ||
  ch == '}' ||
  ch == '(' ||
  ch == ')' ||
  ch == '[' ||
  ch == ']' ||
  ch == ',' ||
  ch == ';' ||
  ch == '|' ||
  ch == '"'
}

///|
fn lex_bif(input : String) -> Result[Array[Token], ModelError] {
  let chars = input.to_array()
  let len = chars.length()
  let tokens : Array[Token] = []
  let mut i = 0
  let mut line = 1
  let mut col = 1

  while i < len {
    let ch = chars[i]
    if is_ws(ch) {
      if ch == '\n' {
        line = line + 1
        col = 1
      } else {
        col = col + 1
      }
      i = i + 1
      continue
    }
    // Line comment //
    if ch == '/' && i + 1 < len && chars[i + 1] == '/' {
      i = i + 2
      col = col + 2
      while i < len && chars[i] != '\n' {
        i = i + 1
        col = col + 1
      }
      continue
    }
    // Block comment /* ... */
    if ch == '/' && i + 1 < len && chars[i + 1] == '*' {
      let start_line = line
      let start_col = col
      i = i + 2
      col = col + 2
      let mut closed = false
      while i < len {
        if chars[i] == '*' && i + 1 < len && chars[i + 1] == '/' {
          i = i + 2
          col = col + 2
          closed = true
          break
        }
        if chars[i] == '\n' {
          line = line + 1
          col = 1
        } else {
          col = col + 1
        }
        i = i + 1
      }
      if !closed {
        return Err(
          LexError(
            "unterminated block comment at line " +
            start_line.to_string() +
            ", col " +
            start_col.to_string(),
          ),
        )
      }
      continue
    }
    // Quoted string
    if ch == '"' {
      let start_line = line
      let start_col = col
      i = i + 1
      col = col + 1
      let buf = StringBuilder::StringBuilder()
      let mut closed = false
      while i < len {
        let c = chars[i]
        if c == '"' {
          i = i + 1
          col = col + 1
          closed = true
          break
        }
        if c == '\\' {
          if i + 1 >= len {
            return Err(
              LexError(
                "unterminated escape in string at line " +
                line.to_string() +
                ", col " +
                col.to_string(),
              ),
            )
          }
          let next = chars[i + 1]
          match next {
            '"' => buf.write_char('"')
            '\\' => buf.write_char('\\')
            'n' => buf.write_char('\n')
            'r' => buf.write_char('\r')
            't' => buf.write_char('\t')
            _ => buf.write_char(next)
          }
          i = i + 2
          col = col + 2
          continue
        }
        if c == '\n' {
          return Err(
            LexError(
              "unterminated string literal at line " +
              start_line.to_string() +
              ", col " +
              start_col.to_string(),
            ),
          )
        }
        buf.write_char(c)
        i = i + 1
        col = col + 1
      }
      if !closed {
        return Err(
          LexError(
            "unterminated string literal at line " +
            start_line.to_string() +
            ", col " +
            start_col.to_string(),
          ),
        )
      }
      tokens.push({
        kind: Quoted(buf.to_string()),
        line: start_line,
        col: start_col,
      })
      continue
    }

    let start_line = line
    let start_col = col
    let punct : TokenKind? = match ch {
      '{' => Some(LBrace)
      '}' => Some(RBrace)
      '(' => Some(LParen)
      ')' => Some(RParen)
      '[' => Some(LBracket)
      ']' => Some(RBracket)
      ',' => Some(Comma)
      ';' => Some(Semicolon)
      '|' => Some(Pipe)
      _ => None
    }
    match punct {
      Some(kind) => {
        tokens.push({ kind, line: start_line, col: start_col, })
        i = i + 1
        col = col + 1
      }
      None => {
        let buf = StringBuilder::StringBuilder()
        while i < len {
          let c = chars[i]
          if is_ws(c) || is_delim(c) {
            break
          }
          if c == '/' &&
            i + 1 < len &&
            (chars[i + 1] == '/' || chars[i + 1] == '*') {
            break
          }
          buf.write_char(c)
          i = i + 1
          col = col + 1
        }
        tokens.push({
          kind: Atom(buf.to_string()),
          line: start_line,
          col: start_col,
        })
      }
    }
  }

  tokens.push({ kind: Eof, line, col, })
  Ok(tokens)
}
