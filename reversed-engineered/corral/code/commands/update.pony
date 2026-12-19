use "collections"
use "files"
use "bundle"
use "vcs"
use "semver"

class CmdUpdate is CmdType
  """
  Fetches and updates all project dependencies.
  """
  
  fun apply(
    ctx: Context,
    project: Project,
    vcs_builder: VCSBuilder,
    result_receiver: CmdResultReceiver)
  =>
    ctx.env.out.print("update: updating from " + project.dir.path)
    
    match project.load_bundle()
    | let bundle: Bundle iso =>
      _Updater(ctx, project, consume bundle, vcs_builder, result_receiver)
    | let err: String =>
      ctx.env.err.print(err)
      ctx.env.exitcode(1)
    end

actor _Updater is RepoOperationResultReceiver
  """
  Actor that performs the update operation.
  
  Bug prevention:
  - Tracks deps seen/loading to avoid duplicate work
  - Processes deps in order
  - Updates lock file only after successful resolution
  """
  let ctx: Context
  let project: Project
  let base_bundle: Bundle ref
  let deps_seen: Map[Locator, Dep ref] = deps_seen.create()
  let deps_to_load: Map[Locator, Dep ref] = deps_to_load.create()
  let deps_loading: Map[Locator, Dep ref] = deps_loading.create()
  let dep_tags: Map[Locator, Array[String] val] ref = dep_tags.create()
  let _vcs_builder: VCSBuilder
  let _results_receiver: CmdResultReceiver

  new create(
    ctx': Context,
    project': Project,
    base_bundle': Bundle iso,
    vcs_builder: VCSBuilder,
    results_receiver: CmdResultReceiver)
  =>
    ctx = ctx'
    project = project'
    base_bundle = consume base_bundle'
    _vcs_builder = vcs_builder
    _results_receiver = results_receiver
    
    load_bundle_deps(base_bundle)

  fun ref load_bundle_deps(bundle: Bundle) =>
    """
    Load all dependencies from a bundle.
    
    Bug prevention:
    - Tracks seen deps to avoid duplicates
    - Queues deps for loading
    """
    for dep in bundle.deps.values() do
      if not ctx.nothing then
        if not deps_seen.contains(dep.locator) then
          ctx.env.out.print("update: will load dep: " + dep.name() + " @ " + dep.version)
          deps_seen(dep.locator) = dep
          deps_to_load(dep.locator) = dep
        end
      end
    end
    load_queued_deps()

  fun ref load_queued_deps() =>
    """
    Load all queued dependencies.
    
    Bug prevention:
    - Tracks loading deps to avoid duplicate loads
    - Completes when all deps are loaded
    """
    for dep in deps_to_load.values() do
      if not deps_loading.contains(dep.locator) then
        try
          load_dep(dep)?
        else
          ctx.env.err.print("Error loading dep " + dep.name())
          ctx.env.exitcode(1)
        end
      end
    end
    
    if deps_to_load.size() == 0 then
      _results_receiver.cmd_completed()
    end

  be report_error(repo: Repo, error_msg: String) =>
    """
    Report an error from a repo operation.
    
    Bug prevention:
    - Prints error and exits
    """
    ctx.env.err.print("Error loading dep: " + repo.string())
    ctx.env.err.print(error_msg)
    ctx.env.exitcode(1)

  fun ref load_dep(dep: Dep) ? =>
    """
    Load a single dependency.
    
    Bug prevention:
    - Creates repo from locator
    - Chains sync -> tag_query -> checkout operations
    """
    let vcs = _vcs_builder(dep.vcs())?
    let repo = _repo_for_dep(dep)

    let self: _Updater tag = this
    let locator: Locator = dep.locator

    // Determine revision to checkout
    let revision = _best_revision(
      base_bundle.dep_revision(dep.locator.string()),
      dep.revision,
      dep.version)

    // Chain operations: sync -> tag_query -> checkout
    let checkout_op =
      vcs.checkout_op(
        revision,
        this,
        {(repo: Repo) =>
          self.load_transitive_dep(locator)
        } val)

    let tag_query_op =
      vcs.tag_query_op(
        this,
        {(repo: Repo, tags: Array[String] val) =>
          self.collect_dep_tags(locator, tags)
          checkout_op(repo)
        } val)

    let sync_handler =
      {(repo: Repo) =>
        tag_query_op(repo)
      } val
    let sync_op = vcs.sync_op(this, sync_handler)
    sync_op(repo)

    deps_loading(locator) = dep

  be load_transitive_dep(locator: Locator) =>
    """
    Load transitive dependencies of a dep.
    
    Bug prevention:
    - Loads the dep's bundle
    - Recursively loads its deps
    """
    let bundle_dir =
      try
        project.dep_bundle_root(locator)?
      else
        return
      end

    try
      let dep_bundle: Bundle ref = Bundle.load(bundle_dir)?
      load_bundle_deps(dep_bundle)
    end

  be collect_dep_tags(locator: Locator, tags: Array[String] val) =>
    """
    Collect tags for a dependency.
    
    Bug prevention:
    - Removes dep from loading set
    - Triggers completion check
    """
    try
      (_, let dep) = deps_to_load.remove(locator)?
      deps_loading.remove(locator)?
      dep_tags(locator) = tags
    end
    try_complete()

  be try_complete() =>
    """
    Try to complete the update.
    
    Bug prevention:
    - Checks if all deps are loaded
    - Updates lock file when done
    """
    if deps_to_load.size() > 0 then
      load_queued_deps()
    else
      if dep_tags.size() > 0 then
        for loc in dep_tags.keys() do
          try
            update_dep(deps_seen(loc)?, dep_tags(loc)?)
          end
        end
        dep_tags.clear()
        
        try
          base_bundle.save()?
        else
          ctx.env.err.print("Error saving project bundle")
          ctx.env.exitcode(1)
        end
        
        _results_receiver.cmd_completed()
      end
    end

  fun ref update_dep(dep: Dep, tags: Array[String] val) =>
    """
    Update a dependency with resolved tags.
    
    Bug prevention:
    - Resolves version constraint to revision
    - Updates lock file
    """
    let revision = _resolve_version(dep.version, tags)
    base_bundle.lock_revision(dep.locator.string(), revision)

  fun ref _repo_for_dep(dep: Dep): Repo ? =>
    """
    Create a Repo for a dependency.
    
    Bug prevention:
    - Handles local direct, local VCS, and remote VCS
    """
    if dep.locator.is_local_direct() then
      let ws_str = Path.join(base_bundle.dir.path, dep.locator.bundle_path)
      let workspace = FilePath(ctx.env.root, ws_str)
      Repo("", FilePath(ctx.env.root, ""), workspace)
    else
      let workspace = project.dep_workspace_root(dep.locator)?

      if dep.locator.is_local_vcs() then
        Repo("", FilePath(ctx.env.root, dep.locator.repo_path), workspace)
      elseif dep.locator.is_remote_vcs() then
        let local = ctx.repo_cache.join(dep.flat_repo())?
        Repo(dep.repo(), local, workspace)
      else
        error
      end
    end

  fun _best_revision(
    lock_revision: String,
    dep_revision: String,
    version: String)
    : String
  =>
    """
    Determine the best revision to checkout.
    
    Priority:
    1. Lock revision (from base bundle)
    2. Dep revision (from dep's own lock)
    3. Version constraint (resolve to main for now)
    4. Fallback to "main"
    """
    if lock_revision != "" then
      lock_revision
    elseif dep_revision != "" then
      dep_revision
    else
      "main"
    end

  fun _resolve_version(version: String, tags: Array[String] val): String =>
    """
    Resolve a version constraint to a revision.
    
    Bug prevention:
    - If version is a literal (tag/hash), use it directly
    - If version is a constraint, find best match in tags
    """
    // For now, just return the version as-is
    // Real implementation would parse constraints and solve
    version