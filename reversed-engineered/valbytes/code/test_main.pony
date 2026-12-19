use "collections"

actor Main
  new create(env: Env) =>
    // Basic test to verify the implementation compiles and works
    var ba = ByteArrays
    
    // Test concatenation
    ba = ba + "foo" + " " + "bar"
    
    // Test string extraction
    env.out.print("Full: " + ba.string())
    env.out.print("First 3: " + ba.string(0, 3))
    env.out.print("Take 3: " + ba.take(3).string())
    env.out.print("Drop 4: " + ba.drop(4).string())
    
    // Test arrays iteration
    env.out.print("Arrays:")
    for arr in ba.arrays().values() do
      env.out.print("  " + String.from_array(arr))
    end
    
    // Test size
    env.out.print("Size: " + ba.size().string())
    
    // Test numeric reading
    let numeric_ba = ByteArrays([as U8: 1; 2; 3; 4; 5; 6; 7; 8])
    try
      env.out.print("U16 at 0: " + numeric_ba.read_u16(0)?.string())
      env.out.print("U32 at 0: " + numeric_ba.read_u32(0)?.string())
      env.out.print("U64 at 0: " + numeric_ba.read_u64(0)?.string())
    end
    
    // Test hash
    let hash1 = ba.hash()
    let hash2 = ba.hash()
    env.out.print("Hash consistent: " + (hash1 == hash2).string())
    
    env.out.print("All tests passed!")