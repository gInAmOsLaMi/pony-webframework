# pony-new

A generator that scaffolds a new Pony web framework app with one command. No
more writing boilerplate by hand — `pony-new myapp` creates a ready-to-build app
with a starter route, templates, a public directory, a build script, and a README.

## Install

```sh
cd pony-webframework
./tools/install.sh
```

This builds `pony-new`, installs it to `~/.local/bin`, and tells you how to add
that directory to your PATH (it adds the line to `~/.bashrc` for you if you run
the suggested export). Restart your shell, or run:

```sh
export PATH="$HOME/.local/bin:$PATH"
```

## Use

```sh
pony-new myapp
cd myapp
./build.sh
./bin/myapp
# open http://localhost:3000/
```

`pony-new` also takes an optional second argument for the target directory:

```sh
pony-new myapp ~/projects
# creates ~/projects/myapp/
```

## What it creates

```
myapp/
├── main.pony          a starter app with a GET / route
├── templates/
│   ├── layout.html    the page shell (title + body)
│   └── home.html      the home page component
├── public/
│   └── index.html     a static placeholder
├── build.sh           builds the app into bin/
└── README.md          quick start
```

The starter `main.pony` builds a page from a `webui` component (the home template)
in a `webui` view (the layout), and serves it with `webapp`. Edit the templates
and rebuild to change the page.

## Requirements

- The Pony web framework packages (this repository's `packages/` directory). The
  generated `build.sh` looks for them at `../pony-webframework/packages` by
  default; set `PONYPATH` to override:

  ```sh
  PONYPATH=/path/to/pony-webframework/packages ./build.sh
  ```

- ponyc 0.78.2 or later, and OpenSSL 3.x headers.