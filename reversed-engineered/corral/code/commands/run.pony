use "files"
use "process"
use "bundle"

class CmdRun is CmdType
  """
  Runs a command with PONYPATH set from bundle deps.
  """
  let args: Array[String] val

  new create(args': Array[String]) =>
    args = recover val Array[String] .> concat(args'.values()) end

  fun requires_bundle(): Bool => false
    """
    Run command doesn't require a bundle.
    """

  fun apply(
    ctx: Context,
    project: Project,
    vcs_builder: VCSBuilder,
    result_receiver: CmdResultReceiver)
  =>
    ctx.env.out.print("run: " + " ".join(args.values()))

    // Build PONYPATH from bundle deps
    let ponypath =
      match project.load_bundle()
      | let bundle: Bundle =>
        _build_ponypath(ctx, project, bundle)
      | let err: String =>
        ctx.env.out.print("run: continuing without a corral.json")
        ""
      end

    if args.size() == 0 then
      ctx.env.err.print("run: no run command provided")
      ctx.env.exitcode(1)
      return
    end

    let binary = args(0)?
    
    try
      let prog = Program(ctx.env, binary)?
      
      let vars =
        if ponypath.size() > 0 then
          recover val
            [as String: "PONYPATH=" + ponypath]
              .> append(ctx.env.vars)
          end
        else
          ctx.env.vars
        end
      
      let action = Action(prog, recover args.slice(1) end, vars)
      
      if not ctx.nothing then
        Runner.run(
          action,
          {(result: ActionResult)(quiet = ctx.quiet) =>
            if not quiet then
              result.print_to(ctx.env.out)
            end
            if not result.successful() then
              ctx.env.exitcode(result.exit_code())
            end
          })
      end
    else
      ctx.env.err.print("run: unable to find binary \"" + binary + "\"")
      ctx.env.exitcode(1)
    end

  fun _build_ponypath(ctx: Context, project: Project, bundle: Bundle): String =>
    """
    Build PONYPATH from bundle's transitive dependencies.
    
    Bug prevention:
    - Uses path list separator for cross-platform compatibility
    - Skips deps that can't be resolved
    """
    let ponypath = recover String end
    var first = true
    
    for dep in bundle.deps.values() do
      try
        let dep_root = project.dep_bundle_root(dep.locator)?
        if not first then
          ponypath.append(Path.list_sep())
        end
        first = false
        ponypath.append(dep_root.path)
      end
    end
    
    ponypath