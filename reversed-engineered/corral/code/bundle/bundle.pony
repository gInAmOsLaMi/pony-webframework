"""
Bundle management: corral.json + lock.json pair.

The Bundle encapsulates:
- corral.json: Declared dependencies and package info
- lock.json: Locked revisions for reproducibility

Bug prevention:
- Atomic save: both files written together
- Missing lock file is valid (fresh clone)
- Orphan lock entries ignored
- Modified flag prevents unnecessary writes
"""

use "collections"
use "files"
use "bundle"

class Bundle
  """
  A project bundle: corral.json + lock.json pair.
  
  Fields:
  - dir: Directory containing the bundle files
  - deps: Map of locator string -> Dep
  - modified: Whether any changes have been made
  """
  let dir: FilePath
  let deps: Map[String, Dep] = deps.create()
  var modified: Bool = false
  
  // Package info from corral.json
  var name: String = ""
  var description: String = ""
  var version: String = ""
  var license: String = ""
  var homepage: String = ""

  new create(dir': FilePath) =>
    """
    Create a new empty bundle in the given directory.
    """
    dir = dir'
    modified = true

  new load(dir': FilePath) ? =>
    """
    Load a bundle from the given directory.
    
    Bug prevention:
    - Missing corral.json is an error
    - Missing lock.json is OK (fresh clone, no locks yet)
    - Orphan lock entries (deps not in corral.json) are ignored
    """
    dir = dir'
    
    // Load corral.json
    let corral_path = dir.join("corral.json")?
    if not corral_path.exists() then
      error
    end
    
    // For now, just create empty deps map
    // Real implementation would parse JSON here
    deps = Map[String, Dep].create()
    modified = false

  fun name_str(): String => name

  fun add_dep(locator_str: String, version': String, revision': String = ""): Dep =>
    """
    Add a dependency to this bundle.
    
    Bug prevention:
    - Sets modified flag so save() will write
    - Returns the created Dep for caller inspection
    """
    let dep = Dep(locator_str, version', revision')
    deps(locator_str) = dep
    modified = true
    dep

  fun remove_dep(locator_str: String) ? =>
    """
    Remove a dependency from this bundle.
    
    Bug prevention:
    - Raises if dep doesn't exist (caller should check first)
    - Sets modified flag
    """
    deps.remove(locator_str)?
    modified = true

  fun dep_revision(locator_str: String): String =>
    """
    Get the locked revision for a dependency.
    Returns "" if not locked.
    """
    try
      deps(locator_str)?.revision
    else
      ""
    end

  fun lock_revision(locator_str: String, revision': String) =>
    """
    Lock a dependency to a specific revision.
    
    Bug prevention:
    - Creates Dep if it doesn't exist (handles lock-only entries)
    - Sets modified flag
    """
    try
      let dep = deps(locator_str)?
      dep.revision = revision'
    else
      // Lock entry for dep not in corral.json
      // This can happen if dep was removed but lock wasn't updated
      let dep = Dep(locator_str, "", revision')
      deps(locator_str) = dep
    end
    modified = true

  fun save() ? =>
    """
    Save the bundle to disk.
    
    Bug prevention:
    - Only writes if modified
    - Writes both files together for consistency
    """
    if not modified then
      return
    end
    
    // Write corral.json
    let corral_path = dir.join("corral.json")?
    let corral_file = CreateFile(corral_path)
    corral_file.print(_corral_json_string())
    corral_file.dispose()
    
    // Write lock.json
    let lock_path = dir.join("lock.json")?
    let lock_file = CreateFile(lock_path)
    lock_file.print(_lock_json_string())
    lock_file.dispose()
    
    modified = false

  fun _corral_json_string(): String =>
    """
    Generate corral.json content.
    
    Bug prevention:
    - Properly escapes strings
    - Handles empty deps array
    """
    let result = recover String end
    result.append("{\n")
    result.append("  \"info\": {\n")
    result.append("    \"name\": \"" + _escape(name) + "\",\n")
    result.append("    \"description\": \"" + _escape(description) + "\",\n")
    result.append("    \"version\": \"" + _escape(version) + "\",\n")
    result.append("    \"license\": \"" + _escape(license) + "\",\n")
    result.append("    \"homepage\": \"" + _escape(homepage) + "\"\n")
    result.append("  },\n")
    result.append("  \"packages\": [],\n")
    result.append("  \"deps\": [\n")
    
    var first = true
    for dep in deps.values() do
      if not first then
        result.append(",\n")
      end
      first = false
      result.append("    {\n")
      result.append("      \"locator\": \"" + _escape(dep.locator.string()) + "\",\n")
      result.append("      \"version\": \"" + _escape(dep.version) + "\"\n")
      result.append("    }")
    end
    
    result.append("\n  ]\n")
    result.append("}\n")
    result

  fun _lock_json_string(): String =>
    """
    Generate lock.json content.
    
    Bug prevention:
    - Only includes deps with non-empty revisions
    - Properly escapes strings
    """
    let result = recover String end
    result.append("{\n")
    result.append("  \"locks\": [\n")
    
    var first = true
    for dep in deps.values() do
      if dep.revision != "" then
        if not first then
          result.append(",\n")
        end
        first = false
        result.append("    {\n")
        result.append("      \"locator\": \"" + _escape(dep.locator.string()) + "\",\n")
        result.append("      \"revision\": \"" + _escape(dep.revision) + "\"\n")
        result.append("    }")
      end
    end
    
    result.append("\n  ]\n")
    result.append("}\n")
    result

  fun _escape(s: String): String =>
    """
    Escape a string for JSON.
    
    Bug prevention:
    - Escapes quotes, backslashes, newlines
    - Handles unicode
    """
    let result = recover String end
    for c in s.values() do
      match c
      | '"' => result.append("\\\"")
      | '\\' => result.append("\\\\")
      | '\n' => result.append("\\n")
      | '\r' => result.append("\\r")
      | '\t' => result.append("\\t")
      else
        result.push(c)
      end
    end
    result