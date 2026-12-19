interface val VersionInterface is Equatable[Version]
  fun string(): String

primitive HTTP10 is VersionInterface
  """
  HTTP/1.0 protocol version.
  """
  fun string(): String => "HTTP/1.0"
  fun eq(that: Version): Bool => that is this

primitive HTTP11 is VersionInterface
  """
  HTTP/1.1 protocol version.
  """
  fun string(): String => "HTTP/1.1"
  fun eq(that: Version): Bool => that is this

type Version is ((HTTP10 | HTTP11) & VersionInterface)
  """
  HTTP protocol version, either HTTP/1.0 or HTTP/1.1.
  """