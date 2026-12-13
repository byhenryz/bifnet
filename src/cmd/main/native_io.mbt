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
fn write_console(text : String, stderr? : Bool = false) -> Bool {
  console_ffi(@utf8.encode(text), if stderr { 1 } else { 0 }) != 0
}
