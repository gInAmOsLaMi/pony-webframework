use "buffered"
use "collections"

actor Main
  new create(env: Env) =>
    try
      env.out.print("=== MessagePack Round-trip Demo ===")
      env.out.print("")

      // Test 1: Simple values
      env.out.print("--- Test 1: Simple values ---")
      _test_simple(env)?

      // Test 2: Complex nested structure
      env.out.print("")
      env.out.print("--- Test 2: Complex nested structure ---")
      _test_complex_nested(env)?

      // Test 3: Binary data
      env.out.print("")
      env.out.print("--- Test 3: Binary data ---")
      _test_binary(env)?

      // Test 4: Streaming decoder
      env.out.print("")
      env.out.print("--- Test 4: Streaming decoder ---")
      _test_streaming(env)?

      // Test 5: Fuzz-ish round-trip tests
      env.out.print("")
      env.out.print("--- Test 5: Fuzz-ish round-trip tests ---")
      _test_fuzz_roundtrip(env)?

      env.out.print("")
      env.out.print("=== All tests passed! ===")
    else
      env.out.print("Error during tests")
    end

  fun _test_simple(env: Env) ? =>
    // Create nested map with int keys, nested arrays
    let w: Writer ref = Writer

    // nil
    MessagePackEncoder.nil(w)

    // bool
    MessagePackEncoder.bool(w, true)
    MessagePackEncoder.bool(w, false)

    // int family
    MessagePackEncoder.int(w, 42)
    MessagePackEncoder.int(w, -10)
    MessagePackEncoder.int(w, -34)
    MessagePackEncoder.int(w, 300)

    // uint family
    MessagePackEncoder.uint(w, 0)
    MessagePackEncoder.uint(w, 127)
    MessagePackEncoder.uint(w, 128)
    MessagePackEncoder.uint(w, 256)

    // floats
    MessagePackEncoder.float_32(w, 3.14159)
    MessagePackEncoder.float_64(w, 2.718281828)

    // str
    MessagePackEncoder.str(w, "hello, msgpack")?
    MessagePackEncoder.fixstr(w, "short")?

    let r: Reader ref = Reader
    for bs in w.done().values() do
      r.append(bs)
    end

    // Decode and verify
    match MessagePackDecoder.nil(r)?
    | let _: None => env.out.print("OK: nil")
    end

    match MessagePackDecoder.bool(r)?
    | let v: Bool =>
      if v then
        env.out.print("OK: bool true")
      else
        error
      end
    end

    match MessagePackDecoder.bool(r)?
    | let v: Bool =>
      if not v then
        env.out.print("OK: bool false")
      else
        error
      end
    end

    match MessagePackDecoder.int(r)?
    | let v: I64 =>
      if v != 42 then error end
      env.out.print("OK: int 42")
    end

    match MessagePackDecoder.int(r)?
    | let v: I64 =>
      if v != -10 then error end
      env.out.print("OK: int -10")
    end

    match MessagePackDecoder.int(r)?
    | let v: I64 =>
      if v != -34 then error end
      env.out.print("OK: int -34")
    end

    match MessagePackDecoder.int(r)?
    | let v: I64 =>
      if v != 300 then error end
      env.out.print("OK: int 300")
    end

    match MessagePackDecoder.uint(r)?
    | let v: U64 =>
      if v != 0 then error end
      env.out.print("OK: uint 0")
    end

    match MessagePackDecoder.uint(r)?
    | let v: U64 =>
      if v != 127 then error end
      env.out.print("OK: uint 127")
    end

    match MessagePackDecoder.uint(r)?
    | let v: U64 =>
      if v != 128 then error end
      env.out.print("OK: uint 128")
    end

    match MessagePackDecoder.uint(r)?
    | let v: U64 =>
      if v != 256 then error end
      env.out.print("OK: uint 256")
    end

    let fv32 = MessagePackDecoder.f32(r)?
    if (fv32 - 3.14159).abs() > 0.0001 then error end
    env.out.print("OK: float32 3.14159")

    let fv64 = MessagePackDecoder.f64(r)?
    if (fv64 - 2.718281828).abs() > 0.000000001 then error end
    env.out.print("OK: float64 2.718281828")

    let s111 = MessagePackDecoder.str(r)?
    if s111 != "hello, msgpack" then error end
    env.out.print("OK: str 'hello, msgpack'")

    let sfix = MessagePackDecoder.fixstr(r)?
    if sfix != "short" then error end
    env.out.print("OK: fixstr 'short'")

    env.out.print("Simple values test passed")

  fun _test_complex_nested(env: Env) ? =>
    let w: Writer ref = Writer

    // Create: map with int keys (converted to strings), nested arrays, binaries
    MessagePackEncoder.map(w, 4)

    // Key "1" -> array [1, 2, 3]
    MessagePackEncoder.str(w, "1")?
    MessagePackEncoder.array(w, 3)
    MessagePackEncoder.uint(w, 1)
    MessagePackEncoder.uint(w, 2)
    MessagePackEncoder.uint(w, 3)

    // Key "2" -> nested map
    MessagePackEncoder.str(w, "2")?
    MessagePackEncoder.map(w, 2)
    MessagePackEncoder.str(w, "inner1")?
    MessagePackEncoder.str(w, "value1")?
    MessagePackEncoder.str(w, "inner2")?
    MessagePackEncoder.uint(w, 42)

    // Key "3" -> binary [0xDE, 0xAD, 0xBE, 0xEF]
    let bin_data = recover val [as U8: 0xDE; 0xAD; 0xBE; 0xEF] end
    MessagePackEncoder.str(w, "3")?
    MessagePackEncoder.bin(w, bin_data)?

    // Key "4" -> timestamp
    MessagePackEncoder.str(w, "4")?
    MessagePackEncoder.timestamp(w, 1609459200, 123456789)? // 2021-01-01 00:00:00 UTC

    // Transfer to reader
    let r: Reader ref = Reader
    for bs in w.done().values() do
      r.append(bs)
    end

    // Decode the map header
    let map_size = MessagePackDecoder.map(r)?
    if map_size != 4 then error end
    env.out.print("OK: decoded map with " + map_size.string() + " entries")

    // Entry 1: string key -> array
    let key1 = MessagePackDecoder.str(r)?
    if key1 != "1" then error end
    let arr_size = MessagePackDecoder.array(r)?
    if arr_size != 3 then error end

    let e1 = MessagePackDecoder.uint(r)?
    let e2 = MessagePackDecoder.uint(r)?
    let e3 = MessagePackDecoder.uint(r)?
    if (e1 != 1) or (e2 != 2) or (e3 != 3) then error end
    env.out.print("OK: nested array decoded correctly")

    // Entry 2: nested map
    let key2 = MessagePackDecoder.str(r)?
    if key2 != "2" then error end
    let inner_size = MessagePackDecoder.map(r)?
    if inner_size != 2 then error end

    let inner_key1 = MessagePackDecoder.str(r)?
    let inner_val1 = MessagePackDecoder.str(r)?
    if (inner_key1 != "inner1") or (inner_val1 != "value1") then error end

    let inner_key2 = MessagePackDecoder.str(r)?
    let inner_val2 = MessagePackDecoder.uint(r)?
    if (inner_key2 != "inner2") or (inner_val2 != 42) then error end
    env.out.print("OK: nested map decoded correctly")

    // Entry 3: binary
    let key3 = MessagePackDecoder.str(r)?
    if key3 != "3" then error end
    let bin = MessagePackDecoder.byte_array(r)?
    if bin.size() != 4 then error end
    if (bin(0)? != 0xDE) or (bin(3)? != 0xEF) then error end
    env.out.print("OK: binary decoded correctly")

    // Entry 4: timestamp
    let key4 = MessagePackDecoder.str(r)?
    if key4 != "4" then error end
    (let ts_sec, let ts_nsec) = MessagePackDecoder.timestamp(r)?
    if ts_sec != 1609459200 then error end
    if ts_nsec != 123456789 then error end
    env.out.print("OK: timestamp decoded correctly")

    env.out.print("Complex nested structure test passed")

  fun _test_binary(env: Env) ? =>
    let w: Writer ref = Writer

    // Encode binary data of various sizes
    let small_bin = recover val [as U8: 0x01; 0x02; 0x03] end
    MessagePackEncoder.bin(w, small_bin)?

    let medium_bin = recover val Array[U8].init(0xAB, 100) end
    MessagePackEncoder.bin(w, medium_bin)?

    // Transfer to reader
    let r: Reader ref = Reader
    for bs in w.done().values() do
      r.append(bs)
    end

    // Decode and verify
    let bin1 = MessagePackDecoder.byte_array(r)?
    if bin1.size() != 3 then error end
    if bin1(0)? != 1 then error end
    env.out.print("OK: small binary decoded")

    let bin2 = MessagePackDecoder.byte_array(r)?
    if bin2.size() != 100 then error end
    if bin2(0)? != 0xAB then error end
    env.out.print("OK: medium binary decoded (100 bytes)")

  fun _test_streaming(env: Env) ? =>
    let w: Writer ref = Writer
    MessagePackEncoder.str(w, "streaming test")?

    let encoded =
      recover val
        let out = Array[U8]
        for chunk in w.done().values() do
          match \exhaustive\ chunk
          | let a: Array[U8] val => out.append(a)
          | let s: String val => out.append(s.array())
          end
        end
        out
      end

    // Split at midpoint to simulate streaming
    let mid = encoded.size() / 2
    let chunk1 = encoded.trim(0, mid)
    let chunk2 = encoded.trim(mid)

    let sd = MessagePackStreamingDecoder

    // First chunk
    sd.append(chunk1)
    match sd.next()
    | NotEnoughData => env.out.print("OK: streaming returned NotEnoughData for partial data")
    else
      error
    end

    // Second chunk
    sd.append(chunk2)
    match sd.next()
    | let s: String val =>
      if s == "streaming test" then
        env.out.print("OK: streaming decoded complete string after second chunk")
      else
        error
      end
    else
      error
    end

  fun _test_fuzz_roundtrip(env: Env) ? =>
    // Property-style round-trip tests
    // Test integers
    for i in Range[U64].till(0, 1000) do
      let w: Writer ref = Writer
      MessagePackEncoder.uint(w, i)
      let r: Reader ref = Reader
      for bs in w.done().values() do
        r.append(bs)
      end
      let decoded = MessagePackDecoder.uint(r)?
      if decoded != i then error end
    end
    env.out.print("OK: 1000 uint round-trips passed")

    // Test ints (positive and negative)
    for i in Range[I64].till(0, 100) do
      let w: Writer ref = Writer
      MessagePackEncoder.int(w, i)
      let r: Reader ref = Reader
      for bs in w.done().values() do
        r.append(bs)
      end
      let decoded = MessagePackDecoder.int(r)?
      if decoded != i then error end
    end
    env.out.print("OK: 100 int round-trips (0-99) passed")

    for i in Range[I64].till(0, 100) do
      let val_i = i - 100 // negative values
      let w: Writer ref = Writer
      MessagePackEncoder.int(w, val_i)
      let r: Reader ref = Reader
      for bs in w.done().values() do
        r.append(bs)
      end
      let decoded = MessagePackDecoder.int(r)?
      if decoded != val_i then error end
    end
    env.out.print("OK: 100 int round-trips (-100 to -1) passed")

    // Test arrays
    for size in Range[U32].till(0, 50) do
      let w: Writer ref = Writer
      MessagePackEncoder.array(w, size)
      var i: U32 = 0
      while i < size do
        MessagePackEncoder.uint(w, i.u64())
        i = i + 1
      end

      let r: Reader ref = Reader
      for bs in w.done().values() do
        r.append(bs)
      end

      let decoded_size = MessagePackDecoder.array(r)?
      if decoded_size != size then error end

      i = 0
      while i < size do
        let v = MessagePackDecoder.uint(r)?
        if v != i.u64() then error end
        i = i + 1
      end
    end
    env.out.print("OK: 50 array round-trips passed (sizes 0-49)")

    // Test maps with string keys
    for size in Range[U32].till(0, 20) do
      let w: Writer ref = Writer
      MessagePackEncoder.map(w, size)
      var i: U32 = 0
      while i < size do
        let key: String val = recover val "key" + i.string() end
        MessagePackEncoder.str(w, key)?
        MessagePackEncoder.uint(w, (i * 100).u64())
        i = i + 1
      end

      let r: Reader ref = Reader
      for bs in w.done().values() do
        r.append(bs)
      end

      let decoded_size = MessagePackDecoder.map(r)?
      if decoded_size != size then error end

      i = 0
      while i < size do
        let key = MessagePackDecoder.str(r)?
        let v = MessagePackDecoder.uint(r)?
        let expected_key: String val = recover val "key" + i.string() end
        if key != expected_key then error end
        if v != (i * 100).u64() then error end
        i = i + 1
      end
    end
    env.out.print("OK: 20 map round-trips passed (sizes 0-19)")

    // Test timestamps
    let test_ts_sec: I64 = 1609459200 // 2021-01-01 00:00:00 UTC
    let test_ts_nsec: U32 = 123456789
    let w: Writer ref = Writer
    MessagePackEncoder.timestamp(w, test_ts_sec, test_ts_nsec)?

    let r: Reader ref = Reader
    for bs in w.done().values() do
      r.append(bs)
    end

    (let ds, let dn) = MessagePackDecoder.timestamp(r)?
    if ds != test_ts_sec then error end
    if dn != test_ts_nsec then error end
    env.out.print("OK: timestamp round-trip passed")