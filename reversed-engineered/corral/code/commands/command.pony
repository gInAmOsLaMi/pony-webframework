use "files"
use "bundle"
use "vcs"

interface CmdType
  """
  A corral command.
  """
  
  fun apply(
    ctx: Context,
    project: Project,
    vcs_builder: VCSBuilder,
    result_receiver: CmdResultReceiver)
    """
    Execute this command.
    """
  
  fun requires_bundle(): Bool => true
    """
    True if this command requires a bundle (corral.json).
    """
  
  fun requires_no_bundle(): Bool => false
    """
    True if this command requires NO bundle (e.g., init).
    """

class val Context
  """
  Context holds options and environment for all commands.
  
  Fields:
  - env: Pony environment (for I/O, process spawning)
  - nothing: Dry-run mode (don't actually apply changes)
  - quiet: Suppress informational output
  - repo_cache: Directory for cached repositories
  """
  let env: Env
  let nothing: Bool
  let quiet: Bool
  let repo_cache: FilePath

  new val create(
    env': Env,
    nothing': Bool,
    quiet': Bool,
    repo_cache': FilePath)
  =>
    env = env'
    nothing = nothing'
    quiet = quiet'
    repo_cache = repo_cache'

class val Project
  """
  Project assists with performing operations on bundles and deps.
  
  Fields:
  - auth: File authority for file operations
  - dir: Project root directory
  """
  let auth: FileAuth
  let dir: FilePath

  new val create(auth': FileAuth, dir': FilePath) =>
    auth = auth'
    dir = dir'

  fun load_bundle(): (Bundle iso^ | String) =>
    """
    Load the bundle from this project's directory.
    Returns Bundle on success, error message on failure.
    """
    try
      Bundle.load(dir)?
    else
      "Error loading bundle files in " + dir.path
    end

  fun corral_dirpath(): FilePath ? =>
    """
    Path to the _corral directory (where deps are stored).
    """
    dir.join("_corral")?

  fun dep_workspace_root(locator: Locator): FilePath ? =>
    """
    Get the workspace root for a dependency.
    """
    if locator.is_local_direct() then
      error
    else
      corral_dirpath()?.join(locator.flat_name())?
    end

  fun dep_bundle_root(locator: Locator): FilePath ? =>
    """
    Get the bundle root for a dependency.
    """
    if locator.is_local_direct() then
      FilePath(auth, Path.join(dir.path, locator.bundle_path))
    else
      corral_dirpath()?.join(
        Path.join(locator.flat_name(), locator.bundle_path))?
    end

interface tag CmdResultReceiver
  """
  Receives notification when a command completes.
  """
  
  be cmd_completed()
    """
    Notify that the command has completed.
    """

interface val VCSBuilder
  """
  Factory for creating VCS instances by name.
  """
  
  fun val apply(kind: String): VCS ?
    """
    Return a VCS instance for the given VCS kind.
    """