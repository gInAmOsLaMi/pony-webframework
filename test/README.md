# test

A Pony web framework app, scaffolded with `pony-new`.

## Run it

```sh
./build.sh
./bin/test
# open http://localhost:3000/
```

## What's here

- `main.pony` — the app: a route that serves the home page.
- `templates/layout.html` — the page shell (title + body).
- `templates/home.html` — the home page component.
- `public/` — static files.
- `build.sh` — builds the app.

## Edit and rebuild

Edit `templates/home.html`, rebuild with `./build.sh`, and reload the page.
For hot reload during development, use the framework's `hotreload-server`.


