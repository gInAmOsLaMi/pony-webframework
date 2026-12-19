use "../stallion"

actor Main
  new create(env: Env) =>
    env.out.print("Testing stallion parser...")
    
    // Test the line scanner
    let buf = Array[U8]
    buf.append("GET /test HTTP/1.1\r\n")
    buf.append("Host: example.com\r\n")
    buf.append("\r\n")
    
    env.out.print("Buffer created with " + buf.size().string() + " bytes")
    
    // Test basic parsing concepts
    env.out.print("Line scan test:")
    match LineScan.next(buf, 0, 8192)
    | let line: Line =>
      env.out.print("Found line: " + line.content_start.string() + " to " + line.content_end.string())
    | BareCRLF =>
      env.out.print("BareCRLF error")
    | LineTooLong =>
      env.out.print("LineTooLong error")
    | LineNeedMore =>
      env.out.print("NeedMore")
    end
    
    env.out.print("Test complete!")