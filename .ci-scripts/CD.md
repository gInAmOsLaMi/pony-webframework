# CD — how verified work reaches users

CD only stands on green CI. Order of gates:
ci.yml green -> tag -> release.yml green gate -> assets.

## The three delivery shapes

1. **Library packages** (`packages/*`): the git tag IS the release — the
   Pony ecosystem has no central registry; consumers point `-p` chains or
   corral at the repo+tag. Discipline: semver tags `vX.Y.Z`, a
   `.release-notes/` entry per user-facing change, CHANGELOG per release.
2. **Tool binaries** (any package with `Main`): release.yml attaches
   linux-x86-64 binaries to the GitHub Release. LINUX ONLY — no other
   targets.
3. **Local deployment**: the bless ritual, scripted — never overwrite a
   running binary:

```bash
# deploy.sh <binary> <install-path>
cp "$1" "$2.new" && mv "$2.new" "$2"
# daemons: relaunch restart-proof
setsid nohup "$2" --daemon >> "$LOG" 2>&1 < /dev/null &
```

## CI build environment

- All jobs run in **our own toolchain image**:
  `ghcr.io/ginamoslami/pony-webframework/toolchain:debian13-latest`
  (public, self-owned on GitHub's registry).
- The image is Debian 13 (glibc — matching production hosts; musl images
  changed test-binary teardown and are not used) and builds from source
  the ponyc fork and its bundled tools (`ponyc`, `pony-lsp`, `pony-lint`,
  `pony-mutate`, `pony-doc`, `pony-dep`, `pony-agent-server`), then
  smoke-gates itself with a real compile-and-run before pushing.
- The image carries the framework's build/link deps (`libssl-dev`,
  `libpq-dev`) and `python3` for `test_all.py`, so CI steps contain no
  environment setup beyond checkout.
- The compiler pin lives in the IMAGE, not the workflow. Drift is checked
  two ways: the soft `test-release` job (upstream nightly compiler) and
  the Monday scheduled rebuild of the toolchain image from fork main.
- `ldd` gate lesson (kept from bring-up): linking the SSL packages needs
  OpenSSL dev files, and `pgclient`/`dbquery` need PostgreSQL dev files —
  real build dependencies, documented in CHANGELOG Notes.

## Versioning

- VERSION file at repo root (single source), tag matches it.
- Bump rule: breaking package API = major; new package/gap landed =
  minor; fixes = patch.

## What is deliberately NOT here

- Third-party package hosting (Cloudsmith or similar registries).
  Distribution = git tags + GitHub Release assets + ghcr images under
  this account. Self-owned compute and registries only.
- Auto-deploy to production hosts — the bless ritual stays manual until
  a self-hosted runner lands.

## Future direction: self-hosted runner

A self-hosted GitHub Actions runner on the production box (likely inside
an Incus container) would remove the Actions minutes consideration, run
CI on the exact production toolchain, and let a deploy job perform the
bless ritual itself (push to main -> binary updates). Wiring at that
point: `runs-on: [self-hosted, linux, pony]` labels on new jobs; the
workflow files are already structured for it.
