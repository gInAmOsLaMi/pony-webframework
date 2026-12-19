use @exit[None](status: I32)
use @fprintf[I32](stream: Pointer[None] tag, fmt: Pointer[U8] tag, ...)
use @pony_os_stderr[Pointer[None]]()

primitive _Unreachable
  """
  Panic primitive for code paths the compiler can't prove are unreachable
  but which must never execute. Prints source location and exits.
  """
  fun apply(loc: SourceLoc = __loc) =>
    @fprintf(
      @pony_os_stderr(),
      ("REACHED UNREACHABLE in %s at line %s\n" +
        "This is a bug — please report it.\n")
        .cstring(),
      loc.file().cstring(),
      loc.line().string().cstring())
    @exit(1)