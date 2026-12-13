///|
suberror CliFailure {
  InputError(String)
  Rejected(String)
}

///|
#borrow(path, ok)
extern "c" fn read_ffi(path : Bytes, ok : @ref.Ref[Int]) -> Bytes = "bifnet_read_file"

///|
#borrow(path, input, extra)
extern "c" fn check_ffi(path : Bytes, input : Bytes, extra : Bytes) -> Int = "bifnet_check_destination"

///|
#borrow(path, input, extra, data)
extern "c" fn write_atomic_ffi(
  path : Bytes,
  input : Bytes,
  extra : Bytes,
  data : Bytes,
) -> Int = "bifnet_write_atomic"

///|
#borrow(data)
extern "c" fn console_ffi(data : Bytes, stderr : Int) -> Int = "bifnet_console"

///|
extern "c" fn exit_process(code : Int) -> Unit = "bifnet_exit"

///|
fn read_text(path : String) -> String raise CliFailure {
  let ok = @ref.Ref(0)
  let data = read_ffi(@utf8.encode(path), ok)
  if ok.val == 0 {
    raise InputError("cannot read file: " + path)
  }
  @utf8.decode(data) catch {
    _ => raise InputError("file is not valid UTF-8: " + path)
  }
}

///|
fn check_out_status(status : Int, out_path : String) -> Unit raise CliFailure {
  if status < 0 {
    raise InputError(
      "--out aliases an input model or report file (same device/inode): " +
      out_path,
    )
  }
  if status == 0 {
    raise InputError("cannot write output file: " + out_path)
  }
}

///|
fn check_destination(
  out_path : String,
  input_path : String,
  extra_path : String,
) -> Unit raise CliFailure {
  let status = check_ffi(
    @utf8.encode(out_path),
    @utf8.encode(input_path),
    @utf8.encode(extra_path),
  )
  check_out_status(status, out_path)
}

///|
fn write_atomic_file(
  out_path : String,
  input_path : String,
  extra_path : String,
  content : String,
) -> Unit raise CliFailure {
  let status = write_atomic_ffi(
    @utf8.encode(out_path),
    @utf8.encode(input_path),
    @utf8.encode(extra_path),
    @utf8.encode(content),
  )
  check_out_status(status, out_path)
}

///|
fn write_console(text : String, stderr? : Bool = false) -> Bool {
  console_ffi(@utf8.encode(text), if stderr { 1 } else { 0 }) != 0
}
