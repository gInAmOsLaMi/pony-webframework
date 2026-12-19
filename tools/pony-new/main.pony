use "files"

// pony-new — scaffold a new Pony web framework app.
//
// Usage:
//   pony-new <app-name> [directory]
//
// Creates a starter app with a main.pony, templates, a public directory, a build
// script, and a README. The app is ready to build and run with the Pony web
// framework.
//
// Build:
//   cd pony-webframework/tools/pony-new
//   ponyc --debug -o ../../build/pony-new .
//
// Then:
//   ./build/pony-new myapp
//   cd myapp && ../../build.sh   (or build manually)

actor Main
  new create(env: Env) =>
    if env.args.size() < 2 then
      env.err.print("usage: pony-new <app-name> [directory]")
      env.exitcode(1)
      return
    end

    let app_name: String val =
      try env.args(1)?
      else ""
      end

    if app_name.size() == 0 then
      env.err.print("error: app name cannot be empty")
      env.exitcode(1)
      return
    end

    // The base directory: the given directory, or the current directory.
    let base: String val =
      if env.args.size() > 2 then
        try env.args(2)? else "." end
      else
        "."
      end

    let app_dir: String val = base + "/" + app_name
    let auth = FileAuth(env.root)

    env.out.print("creating Pony web framework app: " + app_name)

    try
      _scaffold(auth, app_dir, app_name)?
      env.out.print("")
      env.out.print("created " + app_dir + "/")
      env.out.print("")
      env.out.print("next steps:")
      env.out.print("  cd " + app_dir)
      env.out.print("  # build and run with the Pony web framework")
    else
      env.err.print("error: failed to scaffold the app (directory may exist or permissions)")
      env.exitcode(1)
    end

fun _scaffold(auth: FileAuth, app_dir: String, name: String) ? =>
  // Create the app directory. Directory.mkdir creates a directory relative to
  // an existing parent, so open the parent (base) and mkdir the app name within
  // it. The base is "." or the given directory, which must exist.
  let base: String val =
    if app_dir.contains("/") then
      // Strip the trailing "/appname" to get the parent.
      let pos =
        try app_dir.rfind("/")?.usize()
        else app_dir.size()
        end
      app_dir.trim(0, pos)
    else
      "."
    end
  let parent = Directory(FilePath(auth, base))?
  parent.mkdir(name)

  // Now open the created app directory and make its subdirectories.
  let root = Directory(FilePath(auth, app_dir))?
  root.mkdir("templates")
  root.mkdir("public")

  // main.pony — a starter app.
  _write(auth, app_dir + "/main.pony", _main_pony(name))

  // templates/layout.html — the page shell.
  _write(auth, app_dir + "/templates/layout.html", _layout_html())

  // templates/home.html — the home page component.
  _write(auth, app_dir + "/templates/home.html", _home_html(name))

  // public/index.html — a static placeholder.
  _write(auth, app_dir + "/public/index.html", _static_html(name))

  // build.sh — a build script.
  _write(auth, app_dir + "/build.sh", _build_sh(name))

  // README.md — quick start.
  _write(auth, app_dir + "/README.md", _readme(name))

fun _write(auth: FileAuth, path: String, content: String) =>
  match CreateFile(FilePath(auth, path))
  | let f: File =>
    f.write(content)
    f.print("\n")
  end

fun _main_pony(name: String): String val =>
  "use webapp = \"webapp\"\n" +
  "use webui = \"webui\"\n" +
  "use \"net\"\n" +
  "use \"files\"\n" +
  "\n" +
  "// " + name + " — a Pony web framework app.\n" +
  "//\n" +
  "// Build:  ponyc --debug -Dopenssl_3.0.x -o " + name + " . -p /path/to/pony-webframework/packages\n" +
  "// Run:    ./" + name + "\n" +
  "// Then:   open http://localhost:3000/\n" +
  "actor Main is webapp.Notify\n" +
  "  let _env: Env\n" +
  "\n" +
  "  new create(env: Env) =>\n" +
  "    _env = env\n" +
  "    try\n" +
  "      let auth = FileAuth(env.root)\n" +
  "      // The home page: a component in the layout.\n" +
  "      let home = webui.Component.from_file(\n" +
  "        FilePath(auth, \"./templates/home.html\"))?\n" +
  "        .prop(\"title\", \"" + name + "\")\n" +
  "      let page = webui.View.from_file(\n" +
  "        FilePath(auth, \"./templates/layout.html\"))?\n" +
  "        .prop(\"title\", \"" + name + "\")\n" +
  "        .body(home.render()?)\n" +
  "      let html: String val = page.render()?\n" +
  "\n" +
  "      let app = webapp.App(env, \"3000\")\n" +
  "        .>get(\"/\", {(ctx) =>\n" +
  "          let h = webapp.RequestHandler(consume ctx)\n" +
  "          let headers: webapp.Headers val =\n" +
  "            recover val\n" +
  "              let hd = webapp.Headers\n" +
  "              hd.set(\"Content-Type\", \"text/html; charset=utf-8\")\n" +
  "              hd\n" +
  "            end\n" +
  "          h.respond_with_headers(webapp.StatusOK, headers, html)\n" +
  "        } val)\n" +
  "      app.run(this)\n" +
  "    else\n" +
  "      env.err.print(\"failed to build the page\")\n" +
  "      env.exitcode(1)\n" +
  "    end\n" +
  "\n" +
  "  be started(port: String) =>\n" +
  "    _env.out.print(\"listening on :\" + port)\n" +
  "\n" +
  "  be failed(reason: String) =>\n" +
  "    _env.err.print(\"server failed: \" + reason)\n" +
  "    _env.exitcode(1)\n"

fun _layout_html(): String val =>
  "<!doctype html>\n" +
  "<html lang=\"en\">\n" +
  "<head>\n" +
  "<meta charset=\"utf-8\">\n" +
  "<title>{{ title }}</title>\n" +
  "<style>\n" +
  "  body { font-family: system-ui, sans-serif; background: #1e1e2e; color: #cdd6f4;\n" +
  "         max-width: 720px; margin: 2rem auto; padding: 0 1rem; }\n" +
  "  h1 { color: #f5c2e7; }\n" +
  "</style>\n" +
  "</head>\n" +
  "<body>\n" +
  "{{ body }}\n" +
  "</body>\n" +
  "</html>\n"

fun _home_html(name: String): String val =>
  "<h1>Welcome to " + name + "</h1>\n" +
  "<p>Built with the Pony web framework.</p>\n" +
  "<p>Edit <code>templates/home.html</code> and rebuild to see changes.</p>\n"

fun _static_html(name: String): String val =>
  "<!doctype html>\n<html><head><title>" + name + "</title></head>\n" +
  "<body><h1>" + name + "</h1><p>Static files go in public/.</p></body></html>\n"

fun _build_sh(name: String): String val =>
  "#!/usr/bin/env bash\n" +
  "#\n" +
  "# build.sh — build the " + name + " app.\n" +
  "#\n" +
  "# The framework packages are found at ../packages by default (when the app is\n" +
  "# inside the pony-webframework repo). For an app elsewhere, set PONYPATH to\n" +
  "# your pony-webframework/packages directory.\n" +
  "#\n" +
  "# The SSL backend is auto-detected from the installed OpenSSL; override with\n" +
  "# SSL_FLAG (e.g. SSL_FLAG=-Dopenssl_1.1.x ./build.sh).\n" +
  "#\n" +
  "# Usage:\n" +
  "#   ./build.sh                    # build into ./bin/\n" +
  "#   PONYPATH=/path/to/packages ./build.sh\n" +
  "#\n" +
  "set -euo pipefail\n" +
  "\n" +
  "HERE=\"$(cd \"$(dirname \"${BASH_SOURCE[0]}\")\" && pwd)\"\n" +
  "cd \"$HERE\"\n" +
  "\n" +
  "if ! command -v ponyc >/dev/null 2>&1; then\n" +
  "  echo \"error: ponyc not found\" >&2; exit 1\n" +
  "fi\n" +
  "\n" +
  "# The framework packages.\n" +
  "PACKAGES=\"${PONYPATH:-$HERE/../packages}\"\n" +
  "\n" +
  "# The SSL backend flag, auto-detected from the installed OpenSSL.\n" +
  "if [ -z \"${SSL_FLAG:-}\" ]; then\n" +
  "  SSL_FLAG=\"-Dopenssl_3.0.x\"\n" +
  "  if command -v openssl >/dev/null 2>&1; then\n" +
  "    case \"$(openssl version 2>/dev/null | awk '{print $2}' | cut -d. -f1)\" in\n" +
  "      1) SSL_FLAG=\"-Dopenssl_1.1.x\" ;;\n" +
  "      3) SSL_FLAG=\"-Dopenssl_3.0.x\" ;;\n" +
  "      4) SSL_FLAG=\"-Dopenssl_4.0.x\" ;;\n" +
  "    esac\n" +
  "  fi\n" +
  "fi\n" +
  "\n" +
  "mkdir -p bin\n" +
  "# shellcheck disable=SC2086\n" +
  "ponyc --debug $SSL_FLAG -o bin/ . -p \"$PACKAGES\"\n" +
  "echo \"built. Run: ./bin/" + name + "\"\n"

fun _readme(name: String): String val =>
  "# " + name + "\n" +
  "\n" +
  "A Pony web framework app, scaffolded with `pony-new`.\n" +
  "\n" +
  "## Run it\n" +
  "\n" +
  "```sh\n" +
  "./build.sh\n" +
  "./bin/" + name + "\n" +
  "# open http://localhost:3000/\n" +
  "```\n" +
  "\n" +
  "## What's here\n" +
  "\n" +
  "- `main.pony` — the app: a route that serves the home page.\n" +
  "- `templates/layout.html` — the page shell (title + body).\n" +
  "- `templates/home.html` — the home page component.\n" +
  "- `public/` — static files.\n" +
  "- `build.sh` — builds the app.\n" +
  "\n" +
  "## Edit and rebuild\n" +
  "\n" +
  "Edit `templates/home.html`, rebuild with `./build.sh`, and reload the page.\n" +
  "For hot reload during development, use the framework's `hotreload-server`.\n"