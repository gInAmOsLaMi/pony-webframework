use "files"

interface val VCS
  """
  A version control system that can sync, query, and checkout repos.
  """
  
  fun val sync_op(
    result_receiver: RepoOperationResultReceiver,
    next: RepoOperation)
    : RepoOperation
    """
    Create a sync operation (clone or fetch).
    """
  
  fun val tag_query_op(
    result_receiver: RepoOperationResultReceiver,
    receiver: TagListReceiver)
    : RepoOperation
    """
    Create a tag query operation.
    """
  
  fun val checkout_op(
    rev: String,
    result_receiver: RepoOperationResultReceiver,
    next: RepoOperation)
    : RepoOperation
    """
    Create a checkout operation for a specific revision.
    """

interface val RepoOperation
  """
  A chainable operation on a repo.
  
  Operations are composed by passing `next` to the operation
  constructor. When the operation completes successfully,
  it calls `next(repo)`.
  """
  
  fun val apply(repo: Repo)
    """
    Execute this operation on the given repo.
    """

interface tag RepoOperationResultReceiver
  """
  Receives error reports from repo operations.
  """
  
  be report_error(
    repo: Repo,
    error_msg: String)
    """
    Report an error that occurred during a repo operation.
    """

interface tag TagListReceiver
  """
  Receives tag lists from tag query operations.
  """
  
  be apply(repo: Repo, tags: Array[String] val)
    """
    Receive the list of tags for a repo.
    """