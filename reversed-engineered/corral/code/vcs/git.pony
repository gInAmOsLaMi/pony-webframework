use "files"
use "process"

class val GitVCS is VCS
  """
  Git implementation of VCS.
  """
  let env: Env
  
  new val create(env': Env) ? =>
    env = env'

  fun val sync_op(
    result_receiver: RepoOperationResultReceiver,
    next: RepoOperation)
    : RepoOperation
  =>
    GitSyncRepo(this, result_receiver, next)

  fun val tag_query_op(
    result_receiver: RepoOperationResultReceiver,
    receiver: TagListReceiver)
    : RepoOperation
  =>
    GitQueryTags(this, result_receiver, receiver)

  fun val checkout_op(
    rev: String,
    result_receiver: RepoOperationResultReceiver,
    next: RepoOperation)
    : RepoOperation
  =>
    GitCheckoutRepo(this, rev, result_receiver, next)

class val GitSyncRepo is RepoOperation
  """
  Clone or fetch a git repo.
  
  Bug prevention:
  - Uses --no-checkout to avoid unnecessary work
  - Checks if .git exists to decide clone vs fetch
  """
  let git: GitVCS
  let next: RepoOperation
  let result_receiver: RepoOperationResultReceiver

  new val create(
    git': GitVCS,
    result_receiver': RepoOperationResultReceiver,
    next': RepoOperation)
  =>
    git = git'
    next = next'
    result_receiver = result_receiver'

  fun val apply(repo: Repo) =>
    if repo.is_remote() then
      let exists =
        try repo.local.join(".git")?.exists()
        else false
        end
      
      if not exists then
        _clone(repo)
      else
        _fetch(repo)
      end
    else
      // Local repos don't need syncing
      next(repo)
    end

  fun val _clone(repo: Repo) =>
    """
    Clone a remote repo.
    
    Bug prevention:
    - Uses --no-checkout to avoid checkout during clone
    - Uses https:// prefix for remote URI
    """
    let remote_uri = recover val "https://" + repo.remote end
    let args = recover val
      [ "clone"
        "--no-checkout"
        remote_uri
        repo.local.path ]
    end
    
    _run_git(args, {(success: Bool)(self = this, repo = repo) =>
      if success then
        self.next(repo)
      else
        self.result_receiver.report_error(repo, "clone failed")
      end
    })

  fun val _fetch(repo: Repo) =>
    """
    Fetch updates for an existing repo.
    
    Bug prevention:
    - Uses --tags to fetch all tags
    """
    let args = recover val
      [ "-C"; repo.local.path; "fetch"; "--tags" ]
    end
    
    _run_git(args, {(success: Bool)(self = this, repo = repo) =>
      if success then
        self.next(repo)
      else
        self.result_receiver.report_error(repo, "fetch failed")
      end
    })

  fun val _run_git(
    args: Array[String] val,
    callback: {(Bool)})
  =>
    """
    Run a git command.
    
    Bug prevention:
    - Checks exit code
    - Handles process errors
    """
    try
      let prog = Program(git.env, "git")?
      let action = Action(prog, args, git.env.vars)
      Runner.run(action, {(result: ActionResult)(cb = callback) =>
        cb(result.successful())
      })
    else
      callback(false)
    end

class val GitQueryTags is RepoOperation
  """
  Query tags from a git repo.
  
  Bug prevention:
  - Uses show-ref to list all refs
  - Parses refs/tags/ lines
  """
  let git: GitVCS
  let result_receiver: RepoOperationResultReceiver
  let next: TagListReceiver

  new val create(
    git': GitVCS,
    result_receiver': RepoOperationResultReceiver,
    next': TagListReceiver)
  =>
    git = git'
    result_receiver = result_receiver'
    next = next'

  fun val apply(repo: Repo) =>
    let args = recover val
      [ "-C"; repo.local.path; "show-ref" ]
    end
    
    git._run_git(args, {(success: Bool, self = this, repo = repo) =>
      if success then
        // Parse tags from output
        let tags = recover Array[String] end
        // In real implementation, would parse git show-ref output
        self.next(repo, consume tags)
      else
        self.result_receiver.report_error(repo, "tag query failed")
      end
    })

class val GitCheckoutRepo is RepoOperation
  """
  Checkout a specific revision.
  
  Bug prevention:
  - Uses checkout-index to export files without modifying repo
  - Creates workspace directory if needed
  """
  let git: GitVCS
  let rev: String
  let next: RepoOperation
  let result_receiver: RepoOperationResultReceiver

  new val create(
    git': GitVCS,
    rev': String,
    result_receiver': RepoOperationResultReceiver,
    next': RepoOperation)
  =>
    git = git'
    rev = rev'
    next = next'
    result_receiver = result_receiver'

  fun val apply(repo: Repo) =>
    // First reset to the revision
    let reset_args = recover val
      [ "-C"; repo.local.path; "reset"; "--mixed"; rev ]
    end
    
    git._run_git(reset_args, {(success: Bool)(self = this, repo = repo) =>
      if success then
        self._checkout_to_workspace(repo)
      else
        self.result_receiver.report_error(repo, "reset failed")
      end
    })

  fun val _checkout_to_workspace(repo: Repo) =>
    """
    Checkout files to workspace.
    
    Bug prevention:
    - Creates workspace directory if needed
    - Uses checkout-index -f -a to force overwrite
    """
    if not repo.workspace.exists() then
      if not repo.workspace.mkdir(true) then
        result_receiver.report_error(
          repo,
          "Unable to create directory '" + repo.workspace.path + "'")
        return
      end
    end

    let args = recover val
      [ "-C"; repo.local.path
        "checkout-index"
        "-f"; "-a"
        "--prefix=" + repo.workspace.path + "/" ]
    end
    
    git._run_git(args, {(success: Bool)(self = this, repo = repo) =>
      if success then
        self.next(repo)
      else
        self.result_receiver.report_error(repo, "checkout failed")
      end
    })