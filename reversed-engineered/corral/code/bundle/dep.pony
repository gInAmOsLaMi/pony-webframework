"""
Dependency representation.

A Dep combines:
- DepData: The declared dependency (locator + version constraint)
- LockData: The locked revision (if any)

Bug prevention:
- Locator parsed once at construction
- Lock data separate from dep data (allows independent updates)
"""

use "collections"
use "bundle"

class Dep
  """
  A single dependency within a bundle.
  
  Fields:
  - locator: Parsed locator (immutable)
  - version: Version constraint string (e.g., ">=1.0.0, <2.0.0")
  - revision: Locked revision (tag, branch, or commit hash)
  """
  let locator: Locator
  var version: String
  var revision: String

  new create(locator_str: String, version': String, revision': String = "") =>
    """
    Create a new Dep from raw strings.
    """
    locator = Locator(locator_str)
    version = version'
    revision = revision'

  new from_data(locator': Locator, version': String, revision': String = "") =>
    """
    Create from an already-parsed Locator.
    """
    locator = locator'
    version = version'
    revision = revision'

  fun name(): String =>
    """
    Display name for this dependency.
    """
    locator.path()

  fun repo(): String =>
    """
    Repository URL/path for this dependency.
    """
    locator.repo_path + locator.vcs_suffix

  fun flat_repo(): String =>
    """
    Flattened repo name for cache directory.
    """
    repo().replace("/", "_")

  fun vcs(): String =>
    """
    VCS type string (git, hg, bzr, svn).
    Returns "none" for local direct dependencies.
    """
    if locator.vcs_suffix == "" then
      "none"
    else
      locator.vcs_suffix.trim(1)  // Strip the leading "."
    end