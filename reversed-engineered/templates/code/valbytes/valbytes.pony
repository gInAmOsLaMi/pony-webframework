// Minimal valbytes mock for compatibility

class ByteArrays
  """
  A simple byte array accumulator, compatible with the valbytes package API.
  """
  var _data: Array[U8] = Array[U8]

  new create() =>
    _data = Array[U8]

  fun ref push(byte: U8) =>
    _data.push(byte)

  fun ref append(bytes: Array[U8]) =>
    _data.append(bytes)

  fun ref concat(bytes: Array[U8]): ByteArrays =>
    let result = ByteArrays
    result._data = _data.clone()
    result._data.append(bytes)
    result

  fun string(): String =>
    _data.string()