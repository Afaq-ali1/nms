#!/usr/bin/env python3
"""
optics.py - Rx/Tx optical levels for every interface on a Juniper switch, from LibreNMS.

Usage:
  read -s LIBRENMS_TOKEN; export LIBRENMS_TOKEN
  python3 optics.py lhe-1505gm-m1     # one switch by sysName
  python3 optics.py 15                # one switch by LibreNMS device_id
  python3 optics.py gm                # every switch at POP GM
  python3 optics.py gm --bad          # only ports in warning/alarm

No extra packages needed (Python 3 standard library only).
"""
import json
import os
import re
import ssl
import sys
import urllib.request
from concurrent.futures import ThreadPoolExecutor

# Load local settings without requiring python-dotenv. Existing shell variables
# take precedence, and values in .env are never committed (see .gitignore).
def load_dotenv(path=os.path.join(os.path.dirname(os.path.abspath(__file__)), ".env")):
    try:
        with open(path, encoding="utf-8") as env_file:
            for line in env_file:
                line = line.strip()
                if not line or line.startswith("#") or "=" not in line:
                    continue
                key, value = line.split("=", 1)
                key, value = key.strip(), value.strip()
                if value[:1] in ("'", '"') and value[-1:] == value[:1]:
                    value = value[1:-1]
                if key and key not in os.environ:
                    os.environ[key] = value
    except FileNotFoundError:
        pass


load_dotenv()
URL = os.environ.get("LIBRENMS_URL", "https://librenms.kkn.com.pk/api/v0")
TOKEN = os.environ.get("LIBRENMS_TOKEN")
CTX = ssl._create_unverified_context()  # same as curl -k

DESC_RE = re.compile(r"^(?P<ifname>\S+)(?: lane (?P<lane>\d+))? (?P<dir>Rx|Tx) Power$", re.I)
SEVERITY = {0: "OK", 1: "WARN", 2: "ALARM", -1: "N/A"}


def api(path):
    req = urllib.request.Request(URL + path, headers={"X-Auth-Token": TOKEN})
    with urllib.request.urlopen(req, context=CTX, timeout=20) as r:
        return json.load(r)


def find_devices(arg):
    """Match a device_id, an exact sysName, or a POP code (e.g. gm, ba, ra)."""
    devs = api("/devices?type=os&query=junos")["devices"]
    arg = arg.lower()
    if arg.isdigit():
        return [d for d in devs if d["device_id"] == int(arg)]
    exact = [d for d in devs if (d.get("sysName") or "").lower() == arg]
    if exact:
        return exact
    pop = re.compile(rf"^[a-z]+-\d*{re.escape(arg)}-", re.I)
    return sorted((d for d in devs if pop.match(d.get("sysName") or "")),
                  key=lambda d: d["sysName"])


def check(s):
    """Return (severity, label) for one sensor against its own thresholds."""
    v = s.get("sensor_current")
    if v is None:
        return -1, "no reading"
    lo, lo_w = s.get("sensor_limit_low"), s.get("sensor_limit_low_warn")
    hi, hi_w = s.get("sensor_limit"), s.get("sensor_limit_warn")
    if lo is not None and v <= lo:
        return 2, f"below alarm {lo}"
    if hi is not None and v >= hi:
        return 2, f"above alarm {hi}"
    if lo_w is not None and v <= lo_w:
        return 1, f"below warn {lo_w}"
    if hi_w is not None and v >= hi_w:
        return 1, f"above warn {hi_w}"
    return 0, ""


def natural(name):
    return [int(t) if t.isdigit() else t for t in re.split(r"(\d+)", name)]


def fmt(v):
    return "   -   " if v is None else f"{v:7.2f}"


def device_table(dev, only_bad=False):
    did = dev["device_id"]
    sensors = api(f"/devices/{did}/health/device_dbm").get("graphs", [])
    with ThreadPoolExecutor(max_workers=8) as pool:
        details = list(pool.map(
            lambda s: api(f"/devices/{did}/health/device_dbm/{s['sensor_id']}")["graphs"][0],
            sensors))

    ports_raw = api(f"/devices/{did}/ports?columns=ifName,ifOperStatus,ifAlias").get("ports", [])
    port_info = {p["ifName"]: p for p in ports_raw if p.get("ifName")}

    # Group sensors per interface: overall Rx/Tx + per-lane Rx/Tx
    ports = {}
    for s in details:
        m = DESC_RE.match(s.get("sensor_descr", ""))
        if not m:
            continue
        p = ports.setdefault(m["ifname"], {"rx": None, "tx": None, "lanes": {}})
        key = m["dir"].lower()
        if m["lane"] is None:
            p[key] = s
        else:
            p["lanes"].setdefault(int(m["lane"]), {})[key] = s

    rows = []
    for ifname, p in ports.items():
        lanes = p["lanes"]
        # Multi-lane optics (40G/100G) may only report per lane: use the worst lane.
        for key in ("rx", "tx"):
            if p[key] is None:
                cand = [l[key] for l in lanes.values() if key in l and l[key].get("sensor_current") is not None]
                if cand:
                    p[key] = min(cand, key=lambda s: s["sensor_current"])
        checks = [check(p[k]) for k in ("rx", "tx") if p[k]]
        sev, why = max(checks, default=(-1, "no sensors"), key=lambda c: c[0])
        info = port_info.get(ifname, {})
        lane_rx = [lanes[i]["rx"]["sensor_current"] for i in sorted(lanes)
                   if "rx" in lanes[i] and lanes[i]["rx"].get("sensor_current") is not None]
        rows.append({
            "if": ifname, "sev": sev, "why": why,
            "rx": p["rx"]["sensor_current"] if p["rx"] else None,
            "tx": p["tx"]["sensor_current"] if p["tx"] else None,
            "link": info.get("ifOperStatus", "?"),
            "desc": (info.get("ifAlias") or "")[:40],
            "lanes": lane_rx if len(lane_rx) > 1 else [],
        })

    rows.sort(key=lambda r: (-r["sev"], natural(r["if"])))
    if only_bad:
        rows = [r for r in rows if r["sev"] > 0]

    updated = max((s.get("lastupdate") or "" for s in details), default="?")
    print(f"\n{dev['sysName']}  (device {did}, {dev.get('location') or '-'})  polled {updated}")
    if not rows:
        print("  no optic readings" + (" in warning/alarm" if only_bad else ""))
        return
    print(f"  {'STATUS':<6} {'PORT':<14} {'RX dBm':>7} {'TX dBm':>7}  {'LINK':<5} DESCRIPTION")
    for r in rows:
        line = (f"  {SEVERITY[r['sev']]:<6} {r['if']:<14} {fmt(r['rx'])} {fmt(r['tx'])}  "
                f"{r['link']:<5} {r['desc']}")
        if r["why"]:
            line += f"   <- {r['why']}"
        print(line)
        if r["lanes"]:
            print("  " + " " * 21 + "lanes Rx: " + ", ".join(f"{v:.2f}" for v in r["lanes"]))


def main():
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    if not args:
        sys.exit(__doc__)
    if not TOKEN:
        sys.exit("Set LIBRENMS_TOKEN first:  read -s LIBRENMS_TOKEN; export LIBRENMS_TOKEN")
    devs = find_devices(args[0])
    if not devs:
        sys.exit(f"No Junos device matches '{args[0]}' (try a sysName, device_id or POP code like gm)")
    for d in devs:
        try:
            device_table(d, only_bad="--bad" in sys.argv)
        except Exception as e:
            print(f"\n{d['sysName']}: error - {e}")


if __name__ == "__main__":
    main()
