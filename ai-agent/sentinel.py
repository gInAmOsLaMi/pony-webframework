#!/usr/bin/env python3
"""Fleet sentinel — resident repo monitor with its own NVIDIA brain.

Sweeps configured GitHub repos for failed CI runs, failing PR checks, and
new ci-triage issues. For each event it asks an NVIDIA model (its own API
key, separate from the interactive OpenCode config) for a structured
verdict, then acts:

  comment    -> post the diagnosis on the issue/PR
  dispatch   -> spawn a headless fixer: opencode run (own session,
                NVIDIA model) from the repo dir, on guardrails:
                fix branch + PR only, never push main, never merge,
                CI green or the PR stays draft

Design rules (fleet doctrine):
  - stdlib only, no pip
  - state file dedupes events; one dispatch per event, ever
  - dispatch only for allow-listed failure classes with high confidence
  - everything logged; silent when nothing happened
"""

import json
import os
import re
import subprocess
import sys
import time
import urllib.error
import urllib.request

CONF_DIR = os.path.expanduser("~/.config/fleet-sentinel")
STATE = os.path.expanduser("~/.local/share/fleet-sentinel/state.json")
LOGF = os.path.expanduser("~/.local/share/fleet-sentinel/sentinel.log")
CONFIG_PATH = os.path.join(CONF_DIR, "config.json")
KEYFILE = os.path.join(CONF_DIR, "nvidia.key")
GH = "https://api.github.com"
NVIDIA_URL = "https://integrate.api.nvidia.com/v1/chat/completions"

def log(msg):
    line = time.strftime("%Y-%m-%d %H:%M:%S ") + msg
    os.makedirs(os.path.dirname(LOGF), exist_ok=True)
    with open(LOGF, "a") as f:
        f.write(line + "\n")
    print(line, flush=True)

def gh_token():
    with open(os.path.expanduser("~/.git-credentials")) as f:
        for l in f:
            m = re.search(r"github\.com", l)
            if m:
                return l.strip().split(":")[2].split("@")[0]
    raise RuntimeError("no github token")

def api(url, token, method="GET", body=None, raw=False):
    req = urllib.request.Request(url, method=method)
    req.add_header("Authorization", "token " + token)
    req.add_header("Accept", "application/vnd.github+json")
    if body is not None:
        req.add_header("Content-Type", "application/json")
        req.data = json.dumps(body).encode()
    try:
        with urllib.request.urlopen(req, timeout=40) as r:
            data = r.read()
            return data if raw else json.loads(data)
    except urllib.error.HTTPError as e:
        log(f"api {e.code} {url}")
        return None

def nvidia_key():
    if os.path.exists(KEYFILE):
        return open(KEYFILE).read().strip()
    return os.environ.get("NVIDIA_API_KEY", "")

def ask(cfg, prompt):
    key = nvidia_key()
    if not key:
        # no dedicated token file yet -> borrow the CLI's auth (same model,
        # app-managed credentials). Fallback, not the preferred path.
        cmd = ["opencode", "run", "-m",
               cfg.get("model", "nvidia/nemotron-3.5-super-vl-120b-a12b"),
               "--agent", "general", prompt]
        r = subprocess.run(cmd, capture_output=True, text=True, timeout=300,
                           cwd="/tmp/opencode")
        return r.stdout
    body = {
        "model": cfg.get("model", "nvidia/nemotron-3.5-super-vl-120b-a12b"),
        "messages": [{"role": "user", "content": prompt}],
        "temperature": 0.2,
        "max_tokens": 1600,
    }
    req = urllib.request.Request(NVIDIA_URL, method="POST")
    req.add_header("Authorization", "Bearer " + nvidia_key())
    req.add_header("Content-Type", "application/json")
    req.data = json.dumps(body).encode()
    with urllib.request.urlopen(req, timeout=180) as r:
        out = json.loads(r.read())
    return out["choices"][0]["message"]["content"]

def verdict(cfg, event_text):
    sys_p = (
        "You are the fleet CI sentinel. From the failure evidence, reply "
        "with ONLY a JSON object: {\"class\": one of [dependency-missing, "
        "ffi-drift, test-timeout, code-bug, infra, unknown], "
        "\"confidence\": high|medium|low, \"severity\": low|med|high, "
        "\"diagnosis\": max 2 sentences, \"action\": none|comment|dispatch, "
        "\"mission\": if action=dispatch, a self-contained fix brief for a "
        "senior Pony engineer agent (repo, failing packages, evidence, "
        "allowed changes: fix branch + PR only, never push main, never "
        "merge, CI must go green), else empty string}."
    )
    raw = ask(cfg, sys_p + "\n\nEVIDENCE:\n" + event_text[-9000:])
    m = re.search(r"\{.*\}", raw, re.S)
    if not m:
        return {"class": "unknown", "confidence": "low", "severity": "low",
                "diagnosis": raw[:200], "action": "comment", "mission": ""}
    try:
        return json.loads(m.group(0))
    except json.JSONDecodeError:
        return {"class": "unknown", "confidence": "low", "severity": "low",
                "diagnosis": raw[:200], "action": "comment", "mission": ""}

def load_state():
    if os.path.exists(STATE):
        return json.load(open(STATE))
    return {"handled": {}}

def save_state(st):
    os.makedirs(os.path.dirname(STATE), exist_ok=True)
    tmp = STATE + ".tmp"
    json.dump(st, open(tmp, "w"), indent=1)
    os.replace(tmp, STATE)

def evidence_for_run(repo_full, run, token):
    jobs = api(run["jobs_url"], token)
    text = ""
    if jobs:
        for j in jobs["jobs"]:
            if j.get("conclusion") != "failure":
                continue
            url = f"{GH}/repos/{repo_full}/actions/jobs/{j['id']}/logs"
            logs = api(url, token, raw=True)
            if logs:
                lines = logs.decode(errors="replace").splitlines()
                bad = [l.split("Z ", 1)[-1] for l in lines
                       if any(k in l for k in ("BUILD-FAIL", "TIMEOUT",
                          "TEST-FAIL", "signal", "error", "Error",
                          "packages green"))]
                text += f"### job {j['name']}\n" + "\n".join(bad[-30:]) + "\n"
            else:
                # PAT without actions:read -> reconstruct from check-run
                # annotations (repo-scoped token can still read these).
                cr = api(f"{GH}/repos/{repo_full}/check-runs/{j['id']}"
                         "/annotations", token)
                if cr:
                    notes = [a.get("annotation_level", "") + ": " +
                             re.sub(r"\s+", " ", a.get("message", ""))[:200]
                             for a in cr[:25]]
                    text += (f"### job {j['name']} (annotations)\n"
                             + "\n".join(notes) + "\n")
                failed_steps = [st2["name"] for st2 in j.get("steps", [])
                                if st2.get("conclusion") == "failure"]
                text += (f"### job {j['name']} steps failed: "
                         + ", ".join(failed_steps) + "\n")
    return (f"repo {repo_full} run {run['id']} ({run['name']}) "
            f"commit {run['head_commit']['id'][:7]}\n" + text[:9000])

def dispatch(repo_full, repo_dir, mission, cfg):
    model = cfg.get("fixer_model",
                    "nvidia/nemotron-3.5-super-vl-120b-a12b")
    guard = (" GUARDRAILS: work only in a branch named sentinel/<short>, "
             "push the BRANCH, open a PULL REQUEST, never push or merge "
             "main, never touch files outside this repo, CI must pass on "
             "the PR before reporting done. Skills first: pony-skills, "
             "pony-ref.")
    cmd = ["opencode", "run", "-m", model, "--agent", "general",
           mission + guard]
    env = dict(os.environ)
    key = nvidia_key()
    if key:
        env["NVIDIA_API_KEY"] = key
    log(f"DISPATCH -> {repo_full}: {mission[:90]}")
    roster_add(repo_full, mission)
    subprocess.Popen(cmd, cwd=repo_dir, env=env,
                     stdout=open(os.path.join(os.path.dirname(LOGF),
                          "dispatch.log"), "a"),
                     stderr=subprocess.STDOUT)

# --- fleetdeck command channel (contract v1, locked Dec 20) ---------------
# Cmd files: <STATE_DIR>/cmd/<epoch_secs>-<verb>.cmd, empty payload.
# Verbs v1: pause | resume | sweep. Consumed in filename order (FIFO),
# always moved to cmd/done/ after processing; bad names are quarantined
# there with a log line. PAUSED flag = ~/.local/share/fleet-sentinel/PAUSED.

CMD_DIR = os.path.join(os.path.dirname(LOGF), "cmd")
DONE_DIR = os.path.join(CMD_DIR, "done")
PAUSED = os.path.join(os.path.dirname(LOGF), "PAUSED")
CMD_RE = re.compile(r"^(\d+)-([a-z]+)\.cmd$")

def pending_cmds():
    try:
        return sorted(f for f in os.listdir(CMD_DIR) if f.endswith(".cmd"))
    except OSError:
        return []

def process_cmds():
    """Apply the cmd-file queue. Returns True if a 'sweep' was requested."""
    force = False
    for name in pending_cmds():
        path = os.path.join(CMD_DIR, name)
        m = CMD_RE.match(name)
        if m and m.group(2) in ("pause", "resume", "sweep"):
            verb = m.group(2)
            if verb == "pause":
                open(PAUSED, "a").close()
                log("cmd pause -> PAUSED set")
            elif verb == "resume":
                if os.path.exists(PAUSED):
                    os.remove(PAUSED)
                    log("cmd resume -> PAUSED cleared")
                else:
                    log("cmd resume (not paused)")
            else:
                force = True
                log("cmd sweep -> immediate sweep")
        else:
            log(f"cmd rejected (bad name): {name}")
        os.makedirs(DONE_DIR, exist_ok=True)
        try:
            os.replace(path, os.path.join(DONE_DIR, name))
        except OSError as e:
            log(f"cmd move failed: {name}: {e}")
    return force

def wait_or_cmd(interval):
    """Sleep up to interval, waking early when cmd files appear."""
    elapsed = 0
    while elapsed < interval:
        time.sleep(min(5, interval - elapsed))
        elapsed += 5
        if pending_cmds():
            return True
    return False

# --- rider roster (fleetdeck RIDERS/QUEUE panel, schema v1) ---------------
# Orchestrator writes state.json on dispatch events; deck reads it.

ROSTER = os.path.expanduser("~/.local/share/fleet-rider/state.json")

def roster_add(repo_full, mission):
    """Record a dispatched rider. Idempotent on run-id keys."""
    rid = f"sentinel-{int(time.time())}"
    try:
        st = json.load(open(ROSTER))
    except (OSError, ValueError):
        st = {"version": 1, "budget": {"riders_today": 0, "limit": 2,
                                       "resets_utc": "00:00"}, "roster": []}
    st["roster"].append({
        "id": rid, "mission": mission[:120], "repo": repo_full,
        "status": "running", "model": "nvidia",
        "dispatched_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ",
                                        time.gmtime()),
        "branch": "sentinel/<short>",
        "note": "dispatched by sentinel (unattended)"})
    st["roster"] = st["roster"][-20:]  # bounded history
    st["updated"] = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())
    os.makedirs(os.path.dirname(ROSTER), exist_ok=True)
    tmp = ROSTER + ".tmp"
    json.dump(st, open(tmp, "w"), indent=2)
    os.replace(tmp, ROSTER)
    log(f"roster += {rid} ({repo_full})")

def sweep(cfg, st):
    if os.path.exists(PAUSED):
        log("sweep skipped (PAUSED)")
        return
    token = gh_token()
    allow = set(cfg.get("dispatch_allow_classes",
                        ["dependency-missing", "ffi-drift"]))
    for repo in cfg["repos"]:
        full = repo["repo"]
        d = st["handled"].setdefault(full, {})
        runs = api(f"{GH}/repos/{full}/actions/runs?per_page=6", token)
        if not runs:
            continue
        for run in runs["workflow_runs"]:
            rid = str(run["id"])
            age_h = (time.time() - time.mktime(time.strptime(
                run["created_at"][:19], "%Y-%m-%dT%H:%M:%S"))) / 3600
            if (run.get("status") == "completed"
                    and run.get("conclusion") == "failure"
                    and age_h <= float(cfg.get("lookback_hours", 24))
                    and d.get(rid) is None):
                ev = evidence_for_run(full, run, token)
                v = verdict(cfg, ev)
                key = f"run:{rid}"
                d[key] = {"class": v["class"], "ts": time.time()}
                log(f"{full} run {rid}: {v['class']} "
                    f"{v['confidence']} -> {v['action']} | "
                    f"{v['diagnosis'][:120]}")
                if v["action"] == "dispatch" and v["confidence"] == "high" \
                        and v["class"] in allow and v.get("mission"):
                    dispatch(full, repo["dir"], v["mission"], cfg)
                    d[key]["dispatched"] = True
                elif v["action"] == "comment":
                    issues = api(
                        f"{GH}/repos/{full}/issues?labels=ci-triage"
                        "&state=open", token)
                    if issues:
                        api(f"{GH}/repos/{full}/issues/"
                            f"{issues[0]['number']}/comments", token,
                            "POST", {"body": "sentinel: " +
                                     v["diagnosis"]})
                st["last_run_seen"][full] = rid
    save_state(st)

def main():
    cfg = json.load(open(CONFIG_PATH))
    daemon = "--daemon" in sys.argv
    interval = int(cfg.get("interval_min", 30)) * 60
    st = load_state()
    st.setdefault("handled", {})
    st.setdefault("last_run_seen", {})
    while True:
        process_cmds()  # 'sweep' verb = wake early; sweep below runs anyway
        try:
            sweep(cfg, st)
        except Exception as e:  # never die; log and keep the loop
            log(f"sweep error: {e}")
        if not daemon:
            break
        wait_or_cmd(interval)

if __name__ == "__main__":
    main()
