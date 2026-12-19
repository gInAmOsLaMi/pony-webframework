use "files"
use "bundle"

class CmdAdd is CmdType
  """
  Adds a dependency to the project bundle.
  """
  let locator: String
  let version: String

  new create(locator': String, version': String) =>
    locator = locator'
    version = version'

  fun apply(
    ctx: Context,
    project: Project,
    vcs_builder: VCSBuilder,
    result_receiver: CmdResultReceiver)
  =>
    ctx.env.out.print("add: adding: " + locator + " " + version)

    match project.load_bundle()
    | let bundle: Bundle =>
      try
        let dep = bundle.add_dep(locator, version)
        if not ctx.nothing then
          bundle.save()?
          ctx.env.out.print("add: added dep: " + dep.name())
        else
          ctx.env.out.print("add: would have added dep: " + dep.name())
        end
      else
        ctx.env.err.print("add: could not update " + bundle.name_str())
        ctx.env.exitcode(1)
      end
    | let err: String =>
      ctx.env.err.print(err)
      ctx.env.exitcode(1)
    end