# CD — how verified work reaches users (skeleton, Dec 19)

CD only stands on green CI. Order of gates:
ci.yml green (pinned + container) -> tag -> release.yml green gate -> assets.

## The three delivery shapes

1. **Library packages** (packages/*): the git tag IS the release — Pony
   ecosystem has no central registry; consumers point corral/-p chains at
   the repo+tag. Discipline: semver tags `vX.Y.Z`, `.release-notes/`
   entry per user-facing change (fork discipline, already practiced on
   web_link/github_rest_api), CHANGELOG per release.
2. **Tool binaries** (future: any package with Main): release.yml
   attaches linux-x86-64 binaries to the GitHub Release. LINUX ONLY
   (standing order: "dili ta mag windows") — no other targets, ever.
3. **Local deployment** (this box): the blessed ritual, scripted:

```bash
# deploy.sh <binary> <install-path>   (NEVER overwrite a running binary)
cp "$1" "$2.new" && mv "$2.new" "$2"
# daemons: relaunch restart-proof
setsid nohup "$2" --daemon >> "$LOG" 2>&1 < /dev/null &
```

## CI build environment

- The CI/nightly jobs run in the public `ghcr.io/ponylang/ponyc` images
  (`0.78.2` pinned, `release`, `nightly`). These images are **Alpine**
  and ship the compiler only.
- Each job installs the system packages the image lacks: `python3` (to
  run `test_all.py`) and `openssl-dev` (libssl/libcrypto). Without
  `openssl-dev` every SSL package BUILD-FAILs at link with
  `ld.lld: unable to find -lssl/-lcrypto`. This is a genuine build
  dependency of the framework, not a CI quirk — see CHANGELOG Notes.

## Versioning

- VERSION file at repo root (single source), tag matches it.
- Bump rule: breaking package API = major; new package/gap landed =
  minor; fixes = patch. Phase-3 gaps each land as a minor.

## What is deliberately NOT here

- Third-party package hosting (Cloudsmith or similar) — no account,
  no plan (standing order: "wala ta ana"). Distribution = git tags +
  GitHub Release assets, period.
- Container images — LIVE in CI via the ponylang/ponyc images
  (ponyc's INSTALL_DOCKER.md pattern, partner's find Dec 19):
  `ghcr.io/ponylang/ponyc:0.78.2` is the pinned product contract (the
  tag IS the pin — no install step), `:release` tracks the current
  release, `:nightly` is the drift radar (built against main, allowed
  to fail). Verified linux/amd64 + linux/arm64 present on registry.
  LOCAL boxes: this fleet runs inside a container without a docker
  daemon or root — containers locally = partner's Incus exploration
  (his lane); the same ghcr images import cleanly there.
- Auto-deploy + SELF-HOSTED RUNNER — FUTURE DIRECTION (partner, Dec
  19: "i think i can selfhost puhon"): a self-hosted GitHub Actions
  runner, ideally inside the Incus container above. What it unlocks:
  (1) no 2,000-min/month quota — our own compute, run as often as we
  want; (2) CI on the real fleet toolchain (pinned 0.78.2 + house
  compiler + blessed LLVM already on the box) instead of fresh-VM
  approximation; (3) deploy step can run the bless-deploy ritual
  locally (cp .new + mv, daemon relaunch) — push to main, binary
  updates itself; (4) private by default. Wiring when the day comes:
  `runs-on: [self-hosted, linux, pony]` labels + a runner service in
  the container. Root/setup = partner's lane; workflow wiring = mine.
