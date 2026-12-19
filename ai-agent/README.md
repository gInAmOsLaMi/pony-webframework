# fleet sentinel

Resident repo monitor with its own NVIDIA brain and its own token.
Python stdlib only (fleet rule). Replaces human-relay CI watching.

## What it does (every 30 min, or `--once`)

1. Lists failed workflow runs (last 24h) for configured repos
2. Harvests evidence: job logs, or — when the PAT lacks `actions:read` —
   check-run annotations + failed step names
3. Asks the NVIDIA model for a structured verdict
   (`class / confidence / severity / diagnosis / action / mission`)
4. Acts:
   - `comment` → diagnosis on the open ci-triage issue
   - `dispatch` (only high-confidence + allow-listed classes) → spawns a
     headless fixer: `opencode run -m nvidia/... --agent general` in the
     repo dir, with guardrails baked into the mission: **fix branch +
     draft PR only, never push main, never merge, CI must pass**
5. Dedupes via state — one verdict, at most one dispatch, per run, ever

## Files

- code: `ai-agent/sentinel.py` (repo root)
- config: `~/.config/fleet-sentinel/config.json` (repos, models, interval,
  `dispatch_allow_classes`, `lookback_hours`)
- token: `~/.config/fleet-sentinel/nvidia.key` (chmod 600 — the SEPARATE
  NVIDIA key, so fleet spend is isolated from interactive sessions)
- state/log: `~/.local/share/fleet-sentinel/`

## Run

    python3 sentinel.py --once            # one sweep
    setsid nohup python3 sentinel.py --daemon >> \
      ~/.local/share/fleet-sentinel/sentinel.log 2>&1 &   # resident

## Boundaries

- Never merges, never pushes main, never posts upstream
- Only acts on repos in config
- A dispatched fixer produces a PR; CI is the judge; humans merge
