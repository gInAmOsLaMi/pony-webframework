trait tag _FileTarget
  """
  Internal interface for `_FileStreamer` to send file chunks to.
  """
  be _file_chunk(data: Array[U8] val)
  be _file_done()