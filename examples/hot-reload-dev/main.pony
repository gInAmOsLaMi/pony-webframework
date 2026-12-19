use hotreload_server = "hotreload-server"
use "net"

// A hot-reload dev server: edit a file in the watched directory and the browser
// refreshes automatically. The framework's named feature.
//
// Build:  cd pony-webframework && ./build.sh hot-reload-dev
// Run:    ./build/hot-reload-dev ./public 3000
// Then:   open http://localhost:3000/, edit a file in ./public, see it refresh
actor Main is hotreload_server.Notify
  let _env: Env
  let _hr: hotreload_server.HotReload

  new create(env: Env) =>
    _env = env
    let dir =
      if env.args.size() > 1 then
        try env.args(1)? else "./public" end
      else
        "./public"
      end
    let port: String =
      if env.args.size() > 2 then
        try env.args(2)? else "3000" end
      else
        "3000"
      end
    _hr = hotreload_server.HotReload(env, port, dir)
    match _hr.start(this)
    | let s: hotreload_server.Server tag =>
      env.out.print("hot-reload dev server on http://localhost:" + port)
      env.out.print("watching: " + dir)
      env.out.print("edit a file there and the browser refreshes")
    | let err: String =>
      env.err.print("failed: " + err)
      env.exitcode(1)
    end

  be started(port: String) =>
    _env.out.print("listening on :" + port)

  be failed(reason: String) =>
    _env.err.print("server failed: " + reason)
    _env.exitcode(1)
