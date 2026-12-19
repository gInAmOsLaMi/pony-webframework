use "files"
use "bundle"

class CmdRemove is CmdType
  """
  Removes one or more deps from the bundle.
  """
  let locator: String

  new create(locator': String) =>
    locator = locator'

  fun apply(
    ctx: Context,
    project: Project,
    vcs_builder: VCSBuilder,
    result_receiver: CmdResultReceiver)
  =>
    ctx.env.out.print("remove: removing: " + locator)

    match project.load_bundle()
    | let bundle: Bundle =>
      try
        bundle.remove_dep(locator)?
        if not ctx.nothing then
          bundle.save()?
          ctx.env.out.print("remove: removed dep: " + locator)
        else
          ctx.env.out.print("remove: would have removed dep: " + locator)
        end
      else
        ctx.env.err.print("remove: dep not found: " + locator)
        ctx.env.exitcode(1)
      end
    | let err: String =>
      ctx.env.err.print(err)
      ctx.env.exitcode(1)
    end