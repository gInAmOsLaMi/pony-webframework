use "files"
use "bundle"

class CmdList is CmdType
  """
  Lists the deps and packages, including corral details.
  """
  
  fun apply(
    ctx: Context,
    project: Project,
    vcs_builder: VCSBuilder,
    result_receiver: CmdResultReceiver)
  =>
    match project.load_bundle()
    | let bundle: Bundle =>
      ctx.env.out.print("Bundle: " + bundle.name_str())
      ctx.env.out.print("Deps:")
      
      if bundle.deps.size() == 0 then
        ctx.env.out.print("  (none)")
      else
        for dep in bundle.deps.values() do
          ctx.env.out.print("  " + dep.name() + " @ " + dep.version)
          if dep.revision != "" then
            ctx.env.out.print("    locked: " + dep.revision)
          end
        end
      end
      
      result_receiver.cmd_completed()
    | let err: String =>
      ctx.env.err.print(err)
      ctx.env.exitcode(1)
    end