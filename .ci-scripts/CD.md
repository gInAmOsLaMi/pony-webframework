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
- Docker images (nightly-image pattern) — no consumers; revisit only
  if that ever changes.
- Auto-deploy to this box from CI (self-hosted runner) — local runs the
  ritual by hand until the framework is release-grade.
