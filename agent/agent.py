#!/usr/bin/env python3
import argparse
import json
import os
import re
import socket
import subprocess
import sys
import time
from datetime import datetime, timezone
from typing import Any, Dict, List, Optional
from urllib import request, error

CONFIG_PATH = "/etc/pbxwatch/config.json"
DEFAULT_INTERVAL = 30


def log(msg: str) -> None:
    ts = datetime.now(timezone.utc).isoformat()
    print(f"[{ts}] {msg}")


def run_cmd(cmd: str, timeout: int = 10, env: Optional[Dict[str, str]] = None) -> str:
    try:
        proc = subprocess.run(
            cmd,
            shell=True,
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
            text=True,
            timeout=timeout,
            env=env,
        )
        return proc.stdout.strip()
    except Exception:
        return ""


def parse_uptime_seconds(output: str) -> int:
    if not output:
        return 0
    line = next((l for l in output.splitlines() if "uptime" in l.lower()), "")
    day_match = re.search(r"(\d+)\s+day", line)
    time_match = re.search(r"(\d+):(\d+):(\d+)", line)
    days = int(day_match.group(1)) if day_match else 0
    if not time_match:
        return days * 86400
    hours, mins, secs = map(int, time_match.groups())
    return days * 86400 + hours * 3600 + mins * 60 + secs


def parse_active_calls(output: str) -> int:
    match = re.search(r"(\d+)\s+active calls?", output, re.IGNORECASE)
    return int(match.group(1)) if match else 0


def parse_registered_endpoints(output: str) -> int:
    match = re.search(r"Endpoints:\s*(\d+)", output, re.IGNORECASE)
    if match:
        return int(match.group(1))
    lines = [l for l in output.splitlines() if l.strip() and "endpoint" not in l.lower()]
    return max(0, len(lines) - 1)


def parse_asterisk_version(output: str) -> str:
    if not output:
        return "unknown"
    line = output.splitlines()[0]
    return line.strip()


def parse_freepbx_version(output: str) -> str:
    if not output:
        return "unknown"
    line = output.splitlines()[0]
    return line.strip()


def parse_table_lines(output: str) -> List[str]:
    lines: List[str] = []
    for line in output.splitlines():
        cleaned = line.strip()
        if not cleaned:
            continue
        if cleaned.lower().startswith("objects found"):
            continue
        if cleaned.lower().startswith("endpoint"):
            continue
        if cleaned.lower().startswith("registration"):
            continue
        lines.append(cleaned)
    return lines


def parse_endpoints(output: str) -> List[Dict[str, Any]]:
    lines = parse_table_lines(output)
    items: List[Dict[str, Any]] = []
    for line in lines:
        line = line.replace("Endpoint:", "").strip()
        parts = re.split(r"\s{2,}", line)
        endpoint = parts[0] if parts else "unknown"
        status = parts[1] if len(parts) > 1 else "unknown"
        items.append({
            "endpoint": endpoint.split("/")[0],
            "status": status,
            "rawLine": line,
        })
    return items


def parse_registrations(output: str) -> List[Dict[str, Any]]:
    lines = parse_table_lines(output)
    items: List[Dict[str, Any]] = []
    for idx, line in enumerate(lines):
        line = line.replace("Registration:", "").strip()
        parts = re.split(r"\s{2,}", line)
        name = parts[0] if parts else f"trunk_{idx}"
        status = parts[-1] if parts else "unknown"
        items.append({
            "id": f"trunk_{idx}",
            "name": name,
            "status": status,
            "latencyMs": None,
            "rawLine": line,
        })
    return items


def parse_calls(output: str) -> List[Dict[str, Any]]:
    calls: List[Dict[str, Any]] = []
    for idx, line in enumerate(output.splitlines()):
        line = line.strip()
        if not line:
            continue
        parts = line.split("!")
        calls.append({
            "id": parts[11] if len(parts) > 11 and parts[11] else f"call_{idx}",
            "channel": parts[0] if len(parts) > 0 else "",
            "context": parts[1] if len(parts) > 1 else "",
            "from": parts[7] if len(parts) > 7 else "unknown",
            "to": parts[2] if len(parts) > 2 else "unknown",
            "state": parts[4] if len(parts) > 4 else "unknown",
            "duration": parts[10] if len(parts) > 10 else "",
            "rawLine": line,
        })
    return calls


def list_recordings(limit: int = 50) -> List[Dict[str, Any]]:
    base = "/var/spool/asterisk/monitor"
    if not os.path.isdir(base):
        return []
    files: List[Dict[str, Any]] = []
    for root, _dirs, filenames in os.walk(base):
        for name in filenames:
            path = os.path.join(root, name)
            try:
                stat = os.stat(path)
            except Exception:
                continue
            files.append({
                "path": path,
                "name": name,
                "createdAt": datetime.fromtimestamp(stat.st_mtime, tz=timezone.utc).isoformat()
            })
    files.sort(key=lambda x: x["createdAt"], reverse=True)
    trimmed = files[:limit]
    for idx, item in enumerate(trimmed):
        item["id"] = f"rec_{idx}"
    return trimmed


def build_alerts(status: Dict[str, Any]) -> List[Dict[str, Any]]:
    alerts: List[Dict[str, Any]] = []
    now = datetime.now(timezone.utc).isoformat()
    if status.get("registeredEndpoints", 0) == 0:
        alerts.append({
            "id": "endpoints_down",
            "severity": "critical",
            "message": "No endpoints registered",
            "createdAt": now,
        })
    if status.get("activeCalls", 0) > 50:
        alerts.append({
            "id": "high_call_volume",
            "severity": "warning",
            "message": "High call volume detected",
            "createdAt": now,
        })
    return alerts


def ami_ping(host: str, port: int, user: str, secret: str, timeout: int = 5) -> Dict[str, Any]:
    start = time.time()
    try:
        sock = socket.create_connection((host, port), timeout=timeout)
        sock.settimeout(timeout)
        _ = sock.recv(1024)
        login = f"Action: Login\r\nUsername: {user}\r\nSecret: {secret}\r\nEvents: off\r\n\r\n"
        sock.sendall(login.encode("utf-8"))
        data = sock.recv(2048).decode("utf-8", errors="ignore")
        ping = "Action: Ping\r\n\r\n"
        sock.sendall(ping.encode("utf-8"))
        pong = sock.recv(2048).decode("utf-8", errors="ignore")
        sock.close()
        ok = "Success" in data and "Response: Pong" in pong
        return {
            "connected": ok,
            "latencyMs": int((time.time() - start) * 1000),
            "raw": (data + "\n" + pong).strip()
        }
    except Exception as exc:
        return {"connected": False, "error": str(exc)}


def rest_get(base: str, path: str, token: Optional[str]) -> Dict[str, Any]:
    url = base.rstrip("/") + "/" + path.lstrip("/")
    req = request.Request(url, method="GET")
    if token:
        req.add_header("Authorization", f"Bearer {token}")
    try:
        with request.urlopen(req, timeout=8) as resp:
            body = resp.read().decode("utf-8")
            try:
                return json.loads(body)
            except Exception:
                return {"raw": body}
    except Exception as exc:
        return {"error": str(exc)}


def mysql_query(query: str, cfg: Dict[str, Any]) -> List[Dict[str, Any]]:
    host = cfg.get("db_host", "127.0.0.1")
    port = int(cfg.get("db_port", 3306))
    user = cfg.get("db_user")
    password = cfg.get("db_password")
    name = cfg.get("db_name", "asteriskcdrdb")
    if not user or not password:
        return []
    cmd = (
        "mysql -N -B "
        f"-h {host} -P {port} -u {user} "
        f"{name} -e \"{query}\""
    )
    env = os.environ.copy()
    env["MYSQL_PWD"] = str(password)
    out = run_cmd(cmd, timeout=8, env=env)
    rows: List[Dict[str, Any]] = []
    for line in out.splitlines():
        parts = line.split("\t")
        if len(parts) < 7:
            continue
        rows.append({
            "calldate": parts[0],
            "src": parts[1],
            "dst": parts[2],
            "disposition": parts[3],
            "duration": parts[4],
            "uniqueid": parts[5],
            "recordingfile": parts[6],
        })
    return rows


def collect_snapshot(cfg: Dict[str, Any]) -> Dict[str, Any]:
    uptime_out = run_cmd('asterisk -rx "core show uptime"')
    calls_out = run_cmd('asterisk -rx "core show channels count"')
    endpoints_out = run_cmd('asterisk -rx "pjsip show endpoints"')
    regs_out = run_cmd('asterisk -rx "pjsip show registrations"')
    calls_list_out = run_cmd('asterisk -rx "core show channels concise"')
    queues_out = run_cmd('asterisk -rx "queue show"')
    asterisk_ver_out = run_cmd('asterisk -rx "core show version"')
    freepbx_ver_out = run_cmd('fwconsole -V') or run_cmd('fwconsole --version')

    status = {
        "freepbxVersion": parse_freepbx_version(freepbx_ver_out),
        "asteriskVersion": parse_asterisk_version(asterisk_ver_out),
        "uptimeSeconds": parse_uptime_seconds(uptime_out),
        "activeCalls": parse_active_calls(calls_out),
        "registeredEndpoints": parse_registered_endpoints(endpoints_out),
        "timestamp": datetime.now(timezone.utc).isoformat(),
    }

    sips = parse_endpoints(endpoints_out)
    trunks = parse_registrations(regs_out)
    calls = parse_calls(calls_list_out)
    extensions = sips
    recordings = list_recordings()
    alerts = build_alerts(status)

    extra: Dict[str, Any] = {}

    ami_host = cfg.get("ami_host")
    ami_user = cfg.get("ami_user")
    ami_secret = cfg.get("ami_secret")
    ami_port = int(cfg.get("ami_port", 5038))
    if ami_host and ami_user and ami_secret:
        extra["ami"] = ami_ping(str(ami_host), ami_port, str(ami_user), str(ami_secret))

    rest_base = cfg.get("rest_base")
    rest_token = cfg.get("rest_token")
    rest_paths = cfg.get("rest_paths", [])
    if rest_base and isinstance(rest_paths, list) and rest_paths:
        rest_data: Dict[str, Any] = {}
        for path in rest_paths:
            rest_data[str(path)] = rest_get(str(rest_base), str(path), str(rest_token) if rest_token else None)
        extra["rest"] = rest_data

    if cfg.get("db_enabled"):
        query = (
            "select calldate,src,dst,disposition,duration,uniqueid,recordingfile "
            "from cdr order by calldate desc limit 50;"
        )
        extra["cdr"] = mysql_query(query, cfg)

    return {
        "status": status,
        "trunks": trunks,
        "sips": sips,
        "calls": calls,
        "extensions": extensions,
        "recordings": recordings,
        "alerts": alerts,
        "queues": queues_out.splitlines()[:50],
        "extra": extra,
    }


def post_json(url: str, payload: Dict[str, Any], token: str, timeout: int = 10) -> Dict[str, Any]:
    data = json.dumps(payload).encode("utf-8")
    req = request.Request(url, data=data, method="POST")
    req.add_header("Content-Type", "application/json")
    req.add_header("Authorization", f"Bearer {token}")
    with request.urlopen(req, timeout=timeout) as resp:
        body = resp.read().decode("utf-8")
        if not body:
            return {}
        return json.loads(body)


def load_config() -> Dict[str, Any]:
    if not os.path.exists(CONFIG_PATH):
        raise FileNotFoundError(f"Missing config at {CONFIG_PATH}")
    with open(CONFIG_PATH, "r", encoding="utf-8") as fh:
        return json.load(fh)


def run_once(test_only: bool = False) -> int:
    try:
        cfg = load_config()
    except Exception as exc:
        log(f"Config error: {exc}")
        return 2

    api_base = cfg.get("api_base")
    token = cfg.get("agent_token")
    if not api_base or not token:
        log("Config missing api_base or agent_token")
        return 2

    payload: Dict[str, Any] = {
        "agentName": cfg.get("agent_name") or os.uname().nodename,
        "agentVersion": cfg.get("agent_version") or "1.0.0",
    }

    if not test_only:
        payload.update(collect_snapshot(cfg))
    else:
        payload["test"] = True

    try:
        res = post_json(f"{api_base}/agent/checkin", payload, token)
        if res.get("ok"):
            log("Check-in OK")
            return 0
        log("Check-in response missing ok")
        return 1
    except error.HTTPError as exc:
        log(f"HTTP error: {exc.code}")
        return 1
    except Exception as exc:
        log(f"Check-in failed: {exc}")
        return 1


def main() -> int:
    parser = argparse.ArgumentParser(description="PBXWatch agent")
    parser.add_argument("--once", action="store_true", help="Run a single check-in")
    parser.add_argument("--test", action="store_true", help="Test connectivity only")
    parser.add_argument("--interval", type=int, default=DEFAULT_INTERVAL, help="Loop interval")
    args = parser.parse_args()

    if args.once:
        return run_once(test_only=args.test)

    while True:
        code = run_once(test_only=False)
        if code != 0:
            log("Retrying after error")
        time.sleep(max(10, args.interval))


if __name__ == "__main__":
    sys.exit(main())
