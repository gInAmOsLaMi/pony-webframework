use "collections"

actor Main
  new create(env: Env) =>
    var all_passed = true

    // Test 1: Basic multipart/form-data parsing
    try
      all_passed = test_basic_parse(env)? and all_passed
    else
      all_passed = false
    end

    // Test 2: Streaming parse (odd chunk sizes)
    try
      all_passed = test_streaming_parse(env)? and all_passed
    else
      all_passed = false
    end

    // Test 3: Missing close delimiter -> UnexpectedEnd
    try
      all_passed = test_missing_close_delimiter(env)? and all_passed
    else
      all_passed = false
    end

    // Test 4: Oversized header -> HeadersTooLarge
    try
      all_passed = test_oversized_header(env)? and all_passed
    else
      all_passed = false
    end

    // Test 5: Boundary-like sequence inside body must NOT split part
    try
      all_passed = test_boundary_in_body(env)? and all_passed
    else
      all_passed = false
    end

    if all_passed then
      env.out.print("=== All tests passed ===")
    else
      env.out.print("=== SOME TESTS FAILED ===")
      env.exitcode(1)
    end

  fun test_basic_parse(env: Env): Bool ? =>
    // Build embedded multipart/form-data sample
    let boundary = "----WebKitFormBoundary7MA4YWxkTrZu0gW"
    let data = _string_to_u8_array(
      "--" + boundary + "\r\n" +
      "Content-Disposition: form-data; name=\"username\"\r\n\r\n" +
      "alice\r\n" +
      "--" + boundary + "\r\n" +
      "Content-Disposition: form-data; name=\"avatar\"; filename=\"test.png\"\r\n" +
      "Content-Type: image/png\r\n\r\n" +
      "\x00\x01\x02\x03--fake-boundary\x04\x05\r\n" +
      "--" + boundary + "--\r\n")?

    let collector = recover ref TestCollector end
    let parser = MultipartParser(collector, boundary)
    parser.parse(data)
    parser.finish()

    // Verify results
    var passed = true

    if collector.parts.size() != 2 then
      env.out.print("FAIL: expected 2 parts, got " + collector.parts.size().string())
      passed = false
    end

    // Part 1: username
    if collector.parts.size() > 0 then
      let p1 = collector.parts(0)?
      match FormData.field_name(p1.headers)
      | let name1: String val =>
        let val1 = String.from_array(p1.body)
        if name1 != "username" then
          env.out.print("FAIL: part 1 name = " + name1)
          passed = false
        end
        if val1 != "alice" then
          env.out.print("FAIL: part 1 value = " + val1)
          passed = false
        end
      | None =>
        env.out.print("FAIL: part 1 missing field name")
        passed = false
      end
      match FormData.file_name(p1.headers)
      | None => None
      else
        env.out.print("FAIL: part 1 should not have filename")
        passed = false
      end
    end

    // Part 2: avatar
    if collector.parts.size() > 1 then
      let p2 = collector.parts(1)?
      match FormData.field_name(p2.headers)
      | let name2: String val =>
        if name2 != "avatar" then
          env.out.print("FAIL: part 2 name = " + name2)
          passed = false
        end
      | None =>
        env.out.print("FAIL: part 2 missing field name")
        passed = false
      end
      match FormData.file_name(p2.headers)
      | let fname2: String val =>
        if fname2 != "test.png" then
          env.out.print("FAIL: part 2 filename = " + fname2)
          passed = false
        end
      | None =>
        env.out.print("FAIL: part 2 missing filename")
        passed = false
      end
      // Check binary content - should be 21 bytes: \x00\x01\x02\x03--fake-boundary\x04\x05
      let val2 = p2.body
      if val2.size() != 21 then
        env.out.print("FAIL: part 2 body size = " + val2.size().string() + " (expected 21)")
        passed = false
      else
        let expected = recover iso Array[U8] end
        expected.push(0x00)
        expected.push(0x01)
        expected.push(0x02)
        expected.push(0x03)
        expected.push(0x2d)  // '-'
        expected.push(0x2d)  // '-'
        expected.push(0x66)  // 'f'
        expected.push(0x61)  // 'a'
        expected.push(0x6b)  // 'k'
        expected.push(0x65)  // 'e'
        expected.push(0x2d)  // '-'
        expected.push(0x62)  // 'b'
        expected.push(0x6f)  // 'o'
        expected.push(0x75)  // 'u'
        expected.push(0x6e)  // 'n'
        expected.push(0x64)  // 'd'
        expected.push(0x61)  // 'a'
        expected.push(0x72)  // 'r'
        expected.push(0x79)  // 'y'
        expected.push(0x04)
        expected.push(0x05)
        let expected_val = consume expected
        var i: USize = 0
        while i < 21 do
          if val2(i)? != expected_val(i)? then
            env.out.print("FAIL: part 2 body byte " + i.string() + " = " + val2(i)?.string() + " (expected " + expected_val(i)?.string() + ")")
            passed = false
            break
          end
          i = i + 1
        end
      end
    end

    if passed then
      env.out.print("PASS: test_basic_parse")
    end
    passed

  fun test_streaming_parse(env: Env): Bool ? =>
    // Same sample as test_basic_parse but fed in odd chunk sizes
    let boundary = "----WebKitFormBoundary7MA4YWxkTrZu0gW"
    let data = _string_to_u8_array(
      "--" + boundary + "\r\n" +
      "Content-Disposition: form-data; name=\"username\"\r\n\r\n" +
      "alice\r\n" +
      "--" + boundary + "\r\n" +
      "Content-Disposition: form-data; name=\"avatar\"; filename=\"test.png\"\r\n" +
      "Content-Type: image/png\r\n\r\n" +
      "\x00\x01\x00\x02--fake-boundary\x03\x04\r\n" +
      "--" + boundary + "--\r\n")?

    // Feed in odd chunk sizes: 1, 7, 64, 1000 bytes
    let chunk_sizes = Array[USize]
    chunk_sizes.push(1)
    chunk_sizes.push(7)
    chunk_sizes.push(64)
    chunk_sizes.push(1000)
    let collector = recover ref TestCollector end
    let parser = MultipartParser(collector, boundary)

    var offset: USize = 0
    for size in chunk_sizes.values() do
      if offset >= data.size() then break end
      let chunk_size = if (offset + size) > data.size() then data.size() - offset else size end
      let chunk = recover iso Array[U8](chunk_size) end
      var i: USize = 0
      while i < chunk_size do
        chunk.push(data(offset + i)?)
        i = i + 1
      end
      parser.parse(consume chunk)
      offset = offset + chunk_size
    end
    parser.finish()

    // Verify results (same as basic parse)
    var passed = true

    if collector.parts.size() != 2 then
      env.out.print("FAIL streaming: expected 2 parts, got " + collector.parts.size().string())
      passed = false
    end

    if collector.parts.size() > 0 then
      let p1 = collector.parts(0)?
      match FormData.field_name(p1.headers)
      | let name1: String val =>
        let val1 = String.from_array(p1.body)
        if name1 != "username" then
          env.out.print("FAIL streaming: part 1 name = " + name1)
          passed = false
        end
        if val1 != "alice" then
          env.out.print("FAIL streaming: part 1 value = " + val1)
          passed = false
        end
      | None =>
        env.out.print("FAIL streaming: part 1 missing field name")
        passed = false
      end
    end

    if collector.parts.size() > 1 then
      let p2 = collector.parts(1)?
      match FormData.field_name(p2.headers)
      | let name2: String val =>
        if name2 != "avatar" then
          env.out.print("FAIL streaming: part 2 name = " + name2)
          passed = false
        end
      | None =>
        env.out.print("FAIL streaming: part 2 missing field name")
        passed = false
      end
      match FormData.file_name(p2.headers)
      | let fname2: String val =>
        if fname2 != "test.png" then
          env.out.print("FAIL streaming: part 2 filename = " + fname2)
          passed = false
        end
      | None =>
        env.out.print("FAIL streaming: part 2 missing filename")
        passed = false
      end
      let val2 = p2.body
      if val2.size() != 21 then
        env.out.print("FAIL streaming: part 2 body size = " + val2.size().string() + " (expected 21)")
        passed = false
      end
    end

    if passed then
      env.out.print("PASS: test_streaming_parse")
    end
    passed

  fun test_missing_close_delimiter(env: Env): Bool ? =>
    // Missing close delimiter should produce UnexpectedEnd
    let boundary = "boundary123"
    let data = _string_to_u8_array(
      "--" + boundary + "\r\n" +
      "Content-Disposition: form-data; name=\"field\"\r\n\r\n" +
      "value\r\n"
      // No closing --boundary--
    )?

    let collector = recover ref ErrorCollector end
    let parser = MultipartParser(collector, boundary)
    parser.parse(data)
    parser.finish()

    var passed = true
    match collector.get_error()
    | UnexpectedEnd => None
    | let other: MultipartParseError =>
      env.out.print("FAIL: expected UnexpectedEnd, got " + other.string())
      passed = false
    end

    if passed then
      env.out.print("PASS: test_missing_close_delimiter")
    end
    passed

  fun test_oversized_header(env: Env): Bool ? =>
    // Header exceeding max_header_size (default 8192) should produce HeadersTooLarge
    let boundary = "boundary123"
    // Create a header value > 8192 bytes
    var large_header = ""
    var i: USize = 0
    while i < 9000 do
      large_header = large_header + "x"
      i = i + 1
    end
    let data = _string_to_u8_array(
      "--" + boundary + "\r\n" +
      "Content-Disposition: form-data; name=\"field\"\r\n" +
      "X-Custom: " + large_header + "\r\n\r\n" +
      "value\r\n" +
      "--" + boundary + "--\r\n")?

    let collector = recover ref ErrorCollector end
    let parser = MultipartParser(collector, boundary)
    parser.parse(data)
    parser.finish()

    var passed = true
    match collector.get_error()
    | HeadersTooLarge => None
    | let other: MultipartParseError =>
      env.out.print("FAIL: expected HeadersTooLarge, got " + other.string())
      passed = false
    end

    if passed then
      env.out.print("PASS: test_oversized_header")
    end
    passed

  fun test_boundary_in_body(env: Env): Bool ? =>
    // Boundary-like sequence inside body must NOT split the part
    let boundary = "MYBOUNDARY"
    let data = _string_to_u8_array(
      "--" + boundary + "\r\n" +
      "Content-Disposition: form-data; name=\"data\"\r\n\r\n" +
      // Body contains "--MYBOUNDARY" which looks like a boundary but isn't preceded by CRLF
      "prefix--MYBOUNDARYsuffix\r\n" +
      "--" + boundary + "--\r\n")?

    let collector = recover ref TestCollector end
    let parser = MultipartParser(collector, boundary)
    parser.parse(data)
    parser.finish()

    var passed = true

    if collector.parts.size() != 1 then
      env.out.print("FAIL boundary-in-body: expected 1 part, got " + collector.parts.size().string())
      passed = false
    end

    if collector.parts.size() > 0 then
      let p1 = collector.parts(0)?
      let val1 = String.from_array(p1.body)
      let expected = "prefix--MYBOUNDARYsuffix"
      if val1 != expected then
        env.out.print("FAIL boundary-in-body: body = '" + val1 + "' (expected '" + expected + "')")
        passed = false
      end
    end

    if passed then
      env.out.print("PASS: test_boundary_in_body")
    end
    passed

  fun _string_to_u8_array(s: String): Array[U8] val ? =>
    let arr = recover iso Array[U8](s.size()) end
    var i: USize = 0
    while i < s.size() do
      arr.push(s(i)?)
      i = i + 1
    end
    consume arr

class ref TestCollector is MultipartNotify
  let parts: Array[CollectedPart val] iso = recover iso Array[CollectedPart val] end
  var _current_headers: (PartHeaders val | None) = None
  var _current_body: Array[U8] iso = recover iso Array[U8] end

  fun ref part_begin(headers: PartHeaders val) =>
    _current_headers = headers
    _current_body = recover iso Array[U8] end

  fun ref body_chunk(data: Array[U8] val) =>
    _current_body.append(data)

  fun ref part_end() =>
    match _current_headers
    | let h: PartHeaders val =>
      let body = (_current_body = recover iso Array[U8] end)
      let part = CollectedPart._create(h, recover val consume body end)
      parts.push(part)
    end
    _current_headers = None

  fun ref finished() =>
    None

  fun ref parse_error(err: MultipartParseError) =>
    None

class ref CollectedPart
  let headers: PartHeaders val
  let body: Array[U8] val

  new val _create(headers': PartHeaders val, body': Array[U8] val) =>
    headers = headers'
    body = body'

class ref ErrorCollector is MultipartNotify
  var _err: MultipartParseError = UnexpectedEnd

  fun ref parse_error(err: MultipartParseError) =>
    _err = err

  fun box get_error(): MultipartParseError =>
    _err

  fun ref finished() =>
    None

  fun ref part_begin(headers: PartHeaders val) =>
    None

  fun ref body_chunk(data: Array[U8] val) =>
    None

  fun ref part_end() =>
    None
