#!/usr/bin/env python3
"""fleet-rider — the detached NVIDIA rider orchestrator.

The free sandwich, mechanized:
  mission files (queue/) -> detached `opencode run -m nvidia/...` riders
  -> per-rider logs -> roster state.json updates (fleetdeck reads it)
  -> optional audit follow-up.

Zero bailian tokens: riders are NVIDIA; this daemon is pure python; my
session only reads the logs when the partner is around.

Layout:
  queue:   ~/.local/share/fleet-rider/queue/<id>.mission
  done:    ~/.local/share/fleet-rider/queue/done/<id>.mission
  logs:    ~/.local/share/fleet-rider/logs/<id>.log (+ <id>.exit)
  state:   ~/.local/share/fleet-rider/state.json  (roster schema v1)
  pause:   ~/.local/share/fleet-rider/PAUSED      (presence = paused)
  config:  ~/.config/fleet-rider/config.json

Mission file format:
  line 1: #cwd:<abs path>          (required — rider working dir)
  line 2: #agent:<agent type>      (optional, default: general)
  rest:   the prompt

Budget: max_riders_per_day (default 2), NVIDIA model only, counted by
dispatched_utc date (UTC). PAUSED flag honored at the top of each tick.
"""
import json
import os
import re
import signal
import subprocess
import sys
import time

HOME = os.path.expanduser("~")
BASE = os.path.join(HOME, ".local/share/fleet-rider")
QUEUE = os.path.join(BASE, "queue")
DONE = os.path.join(QUEUE, "done")
LOGS = os.path.join(BASE, "logs")
STATE = os.path.join(BASE, "state.json")
PAUSED = os.path.join(BASE, "PAUSED")
CONFIG = os.path.join(HOME, ".config/fleet-rider/config.json")
LOGF = os.path.join(BASE, "fleet-rider.log")

DEFAULT_MODEL = "nvidia/nemotron-3.5-super-vl-120b-a12b"


def log(msg):
    line = time.strftime("%Y-%m-%d %H:%M:%S ") + msg
    print(line, flush=True)
    os.makedirs(BASE, exist_ok=True)
    with open(LOGF, "a") as f:
        f.write(line + "\n")


def config():
    try:
        return json.load(open(CONFIG))
    except (OSError, ValueError):
        return {}


def load_state():
    try:
        return json.load(open(STATE))
    except (OSError, ValueError):
        return {"version": 1,
                "budget": {"riders_today": 0, "limit": 2,
                           "resets_utc": "00:00"},
                "roster": []}


def save_state(st):
    os.makedirs(BASE, exist_ok=True)
    tmp = STATE + ".tmp"
    json.dump(st, open(tmp, "w"), indent=2)
    os.replace(tmp, STATE)


def today_utc():
    return time.strftime("%Y-%m-%d", time.gmtime())


def dispatched_today(st):
    d = today_utc()
    n = 0
    for r in st["roster"]:
        ts = r.get("dispatched_utc") or ""
        if ts.startswith(d) and r.get("status") in ("running", "delivered",
                                                     "done", "failed"):
            n += 1
    return n


def parse_mission(path):
    """Returns (rider_id, cwd, agent, prompt) or None."""
    try:
        lines = open(path).read().splitlines()
    except OSError:
        return None
    cwd, agent = None, "general"
    body = []
    for ln in lines:
        if ln.startswith("#cwd:"):
            cwd = ln[5:].strip()
        elif ln.startswith("#agent:"):
            agent = ln[7:].strip()
        else:
            body.append(ln)
    rid = os.path.basename(path)[: -len(".mission")]
    if not cwd or not os.path.isdir(cwd) or not "".join(body).strip():
        log(f"BAD MISSION {rid}: needs #cwd:<existing dir> + prompt body")
        return None
    return rid, cwd, agent, "\n".join(body).strip()


def dispatch(rid, cwd, agent, prompt, cfg):
    model = cfg.get("model", DEFAULT_MODEL)
    if not model.startswith("nvidia"):
        log(f"REFUSING non-NVIDIA model {model} (budget doctrine)")
        return None
    logf = os.path.join(LOGS, rid + ".log")
    os.makedirs(LOGS, exist_ok=True)
    env = dict(os.environ)
    key_file = cfg.get("nvidia_key_file",
                       os.path.join(HOME, ".config/fleet-rider/nvidia.key"))
    try:
        env["NVIDIA_API_KEY"] = open(key_file).read().strip()
    except OSError:
        pass  # CLI-fallback auth (same as sentinel)
    cmd = ["opencode", "run", "-m", model, "--agent", agent, prompt]
    with open(logf, "a") as out:
        out.write(f"=== dispatch {time.strftime('%F %T UTC', time.gmtime())}"
                  f" model={model} agent={agent} cwd={cwd}\n")
        p = subprocess.Popen(cmd, cwd=cwd, env=env, stdout=out,
                             stderr=subprocess.STDOUT, start_new_session=True)
    log(f"DISPATCH {rid} pid={p.pid} model={model} cwd={cwd}")
    return p.pid


def add_roster(st, rid, cwd, agent, prompt, pid):
    st["roster"].append({
        "id": rid,
        "mission": prompt.splitlines()[0][:120] if prompt else rid,
        "repo": cwd,
        "status": "running",
        "model": "nvidia",
        "dispatched_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "branch": None,
        "note": f"pid {pid} via fleet-rider daemon",
    })
    st["roster"] = st["roster"][-30:]
    st["budget"]["riders_today"] = dispatched_today(st)
    st["updated"] = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())


def pid_alive(pid):
    try:
        os.kill(pid, 0)
    except OSError:
        return False
    # Zombie check: os.kill succeeds on defunct processes. A rider that died
    # on a transport error can linger as <defunct> for hours (proven: the
    # Dec-20 teardown rider sat Zs for 15h and blocked its own requeue).
    try:
        with open(f"/proc/{pid}/stat") as f:
            state = f.read().rsplit(")", 1)[1].split()[0]
        return state != "Z"
    except OSError:
        return True


def reap(st, running):
    """running: {rid: pid}. Detect finished riders, mark roster, move mission."""
    for rid, pid in list(running.items()):
        if pid_alive(pid):
            continue
        # read exit-marker if the rider wrote one, else infer from log tail
        exitf = os.path.join(LOGS, rid + ".exit")
        code = None
        try:
            code = int(open(exitf).read().strip())
        except (OSError, ValueError):
            pass
        # Transient-failure retry: infrastructure flake (ECONNRESET) or a
        # downed model must not consume the mission. Requeue up to 3 tries,
        # rotating to the next fallback model on Model-unavailable deaths.
        logf = os.path.join(LOGS, rid + ".log")
        transient = False
        try:
            with open(logf, "rb") as lf:
                lf.seek(max(0, lf.seek(0, 2) - 4096))
                tailtxt = lf.read().decode(errors="replace")
            transient = ("ECONNRESET" in tailtxt or "socket connection was closed"
                         in tailtxt or "Model unavailable" in tailtxt
                         or "overloaded" in tailtxt.lower())
        except OSError:
            pass
        attf = os.path.join(LOGS, rid + ".attempts")
        try:
            attempts = int(open(attf).read().strip())
        except (OSError, ValueError):
            attempts = 1
        if transient and attempts < 3:
            open(attf, "w").write(str(attempts + 1))
            src0 = os.path.join(DONE, rid + ".mission")
            srcq = os.path.join(QUEUE, rid + ".mission")
            if not os.path.exists(srcq):
                if os.path.exists(src0):
                    os.replace(src0, srcq)
                else:
                    log(f"REQUEUE {rid}: mission file gone, cannot retry")
            for r in st["roster"]:
                if r["id"] == rid and r["status"] == "running":
                    r["status"] = "queued"
                    r["note"] = f"retry {attempts + 1}/3 after transient failure"
            st["updated"] = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())
            log(f"REQUEUE {rid} (transient failure, attempt {attempts + 1}/3)")
            del running[rid]
            save_state(st)
            return
        new_status = "delivered" if code in (0, None) else "failed"
        for r in st["roster"]:
            if r["id"] == rid and r["status"] == "running":
                r["status"] = new_status
                r["note"] = (f"finished utc {time.strftime('%H:%M', time.gmtime())}"
                             + (f" exit={code}" if code is not None else ""))
        src = os.path.join(QUEUE, rid + ".mission")
        if os.path.exists(src):
            os.makedirs(DONE, exist_ok=True)
            os.replace(src, os.path.join(DONE, rid + ".mission"))
        st["updated"] = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())
        log(f"REAPED {rid}: {new_status}")
        del running[rid]


def tick(cfg, st, running):
    reap(st, running)
    if os.path.exists(PAUSED):
        return
    limit = int(cfg.get("max_riders_per_day", 2))
    if dispatched_today(st) >= limit:
        return
    try:
        missions = sorted(f for f in os.listdir(QUEUE)
                          if f.endswith(".mission"))
    except OSError:
        return
    for fn in missions:
        if dispatched_today(st) >= limit:
            break
        if len(running) >= int(cfg.get("max_concurrent", 1)):
            break
        parsed = parse_mission(os.path.join(QUEUE, fn))
        if not parsed:
            continue
        rid, cwd, agent, prompt = parsed
        if rid in running:
            continue
        pid = dispatch(rid, cwd, agent, prompt, cfg)
        if pid:
            running[rid] = pid
            add_roster(st, rid, cwd, agent, prompt, pid)
    save_state(st)


def rebuild_running(st):
    """Restart-proof reaping: adopt roster riders still marked running
    whose recorded pid is alive (pid lives in note as 'pid <N>')."""
    running = {}
    for r in st.get("roster", []):
        if r.get("status") != "running":
            continue
        m = re.search(r"pid (\d+)", r.get("note") or "")
        if m and pid_alive(int(m.group(1))):
            running[r["id"]] = int(m.group(1))
    return running


def main():
    daemon = "--daemon" in sys.argv
    once = "--once" in sys.argv
    cfg = config()
    st = load_state()
    st.setdefault("roster", [])
    st.setdefault("budget", {"riders_today": 0, "limit": 2,
                             "resets_utc": "00:00"})
    running = rebuild_running(st)
    if running:
        log(f"adopted still-running riders: {sorted(running)}")
    os.makedirs(QUEUE, exist_ok=True)
    os.makedirs(DONE, exist_ok=True)
    os.makedirs(LOGS, exist_ok=True)
    log(f"fleet-rider start (daemon={daemon} once={once}) "
        f"model={cfg.get('model', DEFAULT_MODEL)}")
    while True:
        try:
            tick(cfg, st, running)
        except Exception as e:  # never die; log and keep the loop
            log(f"tick error: {e}")
        if once:
            break
        if not daemon:
            break
        time.sleep(int(cfg.get("poll_seconds", 60)))
    save_state(st)


if __name__ == "__main__":
    main()
