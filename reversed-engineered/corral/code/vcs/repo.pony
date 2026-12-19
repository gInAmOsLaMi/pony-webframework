use "files"

class val Repo
  """
  A VCS repository with remote, local cache, and workspace.
  
  Fields:
  - remote: Remote URI (e.g., "github.com/ponylang/corral.git")
  - local: Local clone/cache directory
  - workspace: Directory to checkout files into
  """
  let remote: String
  let local: FilePath
  let workspace: FilePath

  new val create(
    remote': String,
    local': FilePath,
    workspace': FilePath)
  =>
    remote = remote'
    local = local'
    workspace = workspace'

  fun is_remote(): Bool =>
    """
    True if this repo has a remote to fetch from.
    """
    remote != ""

  fun string(): String =>
    """
    Debug string representation.
    """
    "[" + remote + "," + local.path + "," + workspace.path + "]"