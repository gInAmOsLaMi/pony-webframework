use "files"
use "bundle"

class CmdInit is CmdType
  """
  Initializes the corral.json and lock.json files with skeletal information.
  """
  
  fun requires_bundle(): Bool => false
  fun requires_no_bundle(): Bool => true
  
  fun apply(
    ctx: Context,
    project: Project,
    vcs_builder: VCSBuilder,
    result_receiver: CmdResultReceiver)
  =>
    ctx.env.out.print("init: initializing in " + project.dir.path)
    
    // Check if bundle already exists
    let corral_path = project.dir.join("corral.json")?
    if corral_path.exists() then
      ctx.env.err.print("init: corral.json already exists in " + project.dir.path)
      ctx.env.exitcode(1)
      return
    end
    
    if not ctx.nothing then
      try
        let bundle = Bundle(project.dir)
        bundle.name = Path.base(project.dir.path)
        bundle.save()?
        ctx.env.out.print("init: created corral.json and lock.json")
      else
        ctx.env.err.print("init: failed to create bundle files")
        ctx.env.exitcode(1)
      end
    else
      ctx.env.out.print("init: would have created corral.json and lock.json")
    end
    
    result_receiver.cmd_completed()