"""
Dependency locator parsing.

A locator identifies a dependency and has the form:
  repo_path[.vcs_suffix][/bundle_path]

Examples:
  - github.com/ponylang/corral.git           : remote git
  - github.com/ponylang/corral.git/subdir    : remote git, subdir
  - ../local/package                         : local direct (no VCS)
  - ./relative/path.git                      : local git

Bug prevention:
- Single source of truth for parsing
- Handles all VCS suffixes
- Falls back to local path if no suffix matches
- Immutable after construction (val capability)
"""

use "collections"
use "files"

class val Locator is (Comparable[Locator] & Hashable & Stringable)
  """
  Parsed dependency locator.
  
  Fields:
  - repo_path: The repository path (e.g., "github.com/ponylang/corral")
  - vcs_suffix: The VCS type suffix (".git", ".hg", etc.) or "" for local
  - bundle_path: Optional subdirectory within the repo
  
  Capability: val (immutable, shareable across actors)
  """
  let repo_path: String
  let vcs_suffix: String
  let bundle_path: String

  new val create(loc: String) =>
    """
    Parse a locator string into its components.
    
    Bug prevention:
    - Tries each VCS suffix in order
    - If no suffix matches, treats entire string as local path
    - Handles bundle_path with or without leading slash
    """
    let suffixes = [".git"; ".hg"; ".bzr"; ".svn"]
    var rp = ""
    var vs = ""
    var bp = ""
    
    for s in suffixes.values() do
      let parts = loc.split_by(s)
      if parts.size() == 2 then
        try
          rp = parts(0)?
          vs = s
          let p = parts(1)?
          // Strip leading slash from bundle path if present
          bp = if p.at("/") then p.trim(1) else p end
          break
        end
      end
    end
    
    // No VCS suffix found: this is a local direct dependency
    if vs == "" then
      bp = loc
    end
    
    repo_path = rp
    vcs_suffix = vs
    bundle_path = bp

  fun path(): String =>
    """
    Unique name for this locator without VCS suffix.
    Used for cache keys and display.
    """
    if repo_path == "" then
      // Local direct: just the bundle path
      bundle_path
    else
      Path.join(repo_path, bundle_path)
    end

  fun flat_name(): String =>
    """
    Flattened name for use as a directory name.
    Replaces / with _ to avoid nested directories.
    """
    path().replace("/", "_")

  fun string(): String =>
    """
    Full string form of the locator.
    """
    if repo_path == "" then
      bundle_path
    else
      Path.join(repo_path + vcs_suffix, bundle_path)
    end

  fun compare(that: Locator box): Compare =>
    """
    Lexicographic comparison for use in maps and sorting.
    """
    if repo_path != that.repo_path then
      return repo_path.compare(that.repo_path)
    end
    if vcs_suffix != that.vcs_suffix then
      return vcs_suffix.compare(that.vcs_suffix)
    end
    bundle_path.compare(that.bundle_path)

  fun hash(): USize =>
    """
    Hash combining all fields.
    """
    repo_path.hash() xor vcs_suffix.hash() xor bundle_path.hash()

  fun is_vcs(): Bool =>
    """
    True if this locator uses a VCS (has a suffix).
    """
    vcs_suffix != ""

  fun is_local(): Bool =>
    """
    True if this is a local path (not a remote URL).
    """
    (repo_path == "") or repo_path.at(".") or repo_path.at("/")

  fun is_remote_vcs(): Bool =>
    """
    True if this is a remote VCS dependency.
    """
    is_vcs() and not is_local()

  fun is_local_vcs(): Bool =>
    """
    True if this is a local VCS dependency.
    """
    is_vcs() and is_local()

  fun is_local_direct(): Bool =>
    """
    True if this is a local direct dependency (no VCS).
    """
    not is_vcs() and is_local()