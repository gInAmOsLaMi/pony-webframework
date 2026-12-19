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

## Versioning

- VERSION file at repo root (single source), tag matches it.
- Bump rule: breaking package API = major; new package/gap landed =
  minor; fixes = patch. Phase-3 gaps each land as a minor.

## What is deliberately NOT here

- Third-party package hosting (Cloudsmith or similar) — no account,
  no plan (standing order: "wala ta ana"). Distribution = git tags +
  GitHub Release assets, period.
- Container images — FUTURE DIRECTION (partner, Dec 19: "pangitaan ko
  ug paagi... docker image or mas maayo siguro incus container puhon"):
  a reproducible build/run environment as a Docker image or, preferred,
  an Incus container. Exploration owned by the partner (root tasks are
  his lane); when a path lands, wire it here (image build job in
  release.yml or an incus profile in-repo). NOT a Cloudsmith-style
  third-party registry — hosting stays self-owned.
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
