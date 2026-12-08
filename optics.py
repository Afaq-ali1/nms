#!/usr/bin/env python3
"""
optics.py - Rx/Tx optical levels for every interface on a Juniper switch, from LibreNMS.

Usage:
  python3 optics.py lhe-1505gm-m1     # one switch by sysName
  python3 optics.py 15                # one switch by LibreNMS device_id
  python3 optics.py gm                # every switch at POP GM
  python3 optics.py gm --bad          # only ports in warning/alarm
  python3 optics.py lhe-1505gm-m1 --watch xe-0/0/4   # LIVE, straight from the switch

Settings are read from the environment or from a .env file next to this script:
  LIBRENMS_URL=https://librenms.kkn.com.pk/api/v0
  LIBRENMS_TOKEN=...
  SNMP_COMMUNITY=...        # read-only community, only needed for LIVE readings

This file is also imported by server.py (the mobile app API).
No extra packages needed (Python 3 standard library only).
"""
import json
import os
import re
import ssl
import sys
import threading
import time
import urllib.request
from concurrent.futures import ThreadPoolExecutor

import snmp


def _load_env():
    """Minimal .env loader: KEY=value lines; real environment variables win."""
    path = os.path.join(os.path.dirname(os.path.abspath(__file__)), ".env")
    try:
        with open(path, encoding="utf-8") as f:
            for line in f:
                line = line.strip()
                if not line or line.startswith("#") or "=" not in line:
                    continue
                key, val = line.split("=", 1)
                os.environ.setdefault(key.strip(), val.strip().strip('"').strip("'"))
    except FileNotFoundError:
        pass


_load_env()

URL = os.environ.get("LIBRENMS_URL", "https://librenms.kkn.com.pk/api/v0").rstrip("/")
TOKEN = os.environ.get("LIBRENMS_TOKEN")
CTX = ssl._create_unverified_context()  # same as curl -k

DESC_RE = re.compile(r"^(?P<ifname>\S+)(?: lane (?P<lane>\d+))? (?P<dir>Rx|Tx) Power$", re.I)
POP_RE = re.compile(r"^[a-z]+-\d*([a-z]+)-", re.I)   # lhe-1505gm-m1 -> GM
SEVERITY = {0: "OK", 1: "WARN", 2: "ALARM", -1: "N/A"}


# ---------------------------------------------------------------- LibreNMS access

def api(path):
    req = urllib.request.Request(URL + path, headers={"X-Auth-Token": TOKEN})
    with urllib.request.urlopen(req, context=CTX, timeout=20) as r:
        return json.load(r)


_cache = {}
_cache_lock = threading.Lock()


def cached(key, ttl, fn, refresh=False):
    """Small in-memory cache so many phones don't hammer LibreNMS."""
    with _cache_lock:
        hit = _cache.get(key)
    if hit and not refresh and time.time() - hit[0] < ttl:
        return hit[1]
    value = fn()
    with _cache_lock:
        _cache[key] = (time.time(), value)
    return value


def pop_of(sysname):
    m = POP_RE.match(sysname or "")
    return m.group(1).upper() if m else None


def list_devices():
    """All Junos devices that are polled by SNMP (ping-only devices have no optics)."""
    devs = cached("devices", 120, lambda: api("/devices?type=os&query=junos")["devices"])
    return [d for d in devs if not d.get("snmp_disable") and not d.get("disabled")]


def find_devices(arg):
    """Match a device_id, an exact sysName, or a POP code (e.g. gm, ba, ra)."""
    devs = list_devices()
    arg = str(arg).strip().lower()
    if arg.isdigit():
        return [d for d in devs if d["device_id"] == int(arg)]
    exact = [d for d in devs if (d.get("sysName") or "").lower() == arg]
    if exact:
        return exact
    return sorted((d for d in devs if (pop_of(d.get("sysName")) or "").lower() == arg),
                  key=lambda d: d["sysName"])


# ---------------------------------------------------------------- evaluation

def check(s):
    """Return (severity, reason) for one sensor against its own thresholds."""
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


def limits(s):
    if not s:
        return None
    return {"high_alarm": s.get("sensor_limit"), "high_warn": s.get("sensor_limit_warn"),
            "low_warn": s.get("sensor_limit_low_warn"), "low_alarm": s.get("sensor_limit_low")}


def natural(name):
    return [int(t) if t.isdigit() else t for t in re.split(r"(\d+)", name)]


def _fetch_device(did):
    sensors = api(f"/devices/{did}/health/device_dbm").get("graphs", [])
    with ThreadPoolExecutor(max_workers=8) as pool:
        details = list(pool.map(
            lambda s: api(f"/devices/{did}/health/device_dbm/{s['sensor_id']}")["graphs"][0],
            sensors))
    ports = api(f"/devices/{did}/ports?columns=ifName,ifIndex,ifOperStatus,ifAlias").get("ports", [])
    return details, ports


def device_optics(dev, refresh=False):
    """All optic interfaces of one device, worst first.

    Returns {"device": {...}, "polled": "...", "counts": {...}, "ports": [row, ...]}
    """
    did = dev["device_id"]
    details, ports_raw = cached(f"dev{did}", 30, lambda: _fetch_device(did), refresh)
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
                cand = [l[key] for l in lanes.values()
                        if key in l and l[key].get("sensor_current") is not None]
                if cand:
                    p[key] = min(cand, key=lambda s: s["sensor_current"])
        checks = [check(p[k]) for k in ("rx", "tx") if p[k]]
        sev, why = max(checks, default=(-1, "no sensors"), key=lambda c: c[0])
        info = port_info.get(ifname, {})
        lane_rows = [{"lane": i,
                      "rx": lanes[i].get("rx", {}).get("sensor_current"),
                      "tx": lanes[i].get("tx", {}).get("sensor_current")}
                     for i in sorted(lanes)]
        rows.append({
            "if": ifname,
            "sev": sev,
            "status": SEVERITY[sev],
            "why": why,
            "rx": p["rx"]["sensor_current"] if p["rx"] else None,
            "tx": p["tx"]["sensor_current"] if p["tx"] else None,
            "rx_limits": limits(p["rx"]),
            "tx_limits": limits(p["tx"]),
            "link": info.get("ifOperStatus") or "?",
            "desc": info.get("ifAlias") or "",
            "lanes": lane_rows if len(lane_rows) > 1 else [],
        })

    rows.sort(key=lambda r: (-r["sev"], natural(r["if"])))
    counts = {k: 0 for k in ("ALARM", "WARN", "OK", "N/A")}
    for r in rows:
        counts[r["status"]] += 1
    return {
        "device": {"id": did, "name": dev.get("sysName"), "location": dev.get("location"),
                   "pop": pop_of(dev.get("sysName"))},
        "polled": max((s.get("lastupdate") or "" for s in details), default="") or None,
        "counts": counts,
        "ports": rows,
    }


# ---------------------------------------------------------------- LIVE (direct SNMP)

IF_OPER_STATUS = ".1.3.6.1.2.1.2.2.1.8."   # + ifIndex ; 1 = up, 2 = down
SNMP_COMMUNITY = os.environ.get("SNMP_COMMUNITY")
SNMP_PORT = int(os.environ.get("SNMP_PORT", "161"))


def _live_map(did):
    """Which OID holds which reading, per interface. Built from LibreNMS, cached 1 h."""
    def build():
        details, ports_raw = _fetch_device(did)
        index = {p["ifName"]: p for p in ports_raw if p.get("ifName")}
        ports = {}
        for s in details:
            m = DESC_RE.match(s.get("sensor_descr", ""))
            if not m or not s.get("sensor_oid"):
                continue
            p = ports.setdefault(m["ifname"], {"sensors": [],
                                               "ifindex": index.get(m["ifname"], {}).get("ifIndex"),
                                               "alias": index.get(m["ifname"], {}).get("ifAlias") or ""})
            p["sensors"].append({
                "dir": m["dir"].lower(),
                "lane": None if m["lane"] is None else int(m["lane"]),
                "oid": "." + s["sensor_oid"].strip("."),
                "scale": (s.get("sensor_multiplier") or 1) / (s.get("sensor_divisor") or 1),
                "sensor": s,
            })
        return ports
    return cached(f"livemap{did}", 3600, build)


def live_optics(dev, ifname=None):
    """Read optic power straight from the switch (SNMP), bypassing LibreNMS's 5-minute poll.

    ifname=None reads every optic port on the device. Same row format as device_optics().
    """
    if not SNMP_COMMUNITY:
        raise RuntimeError("SNMP_COMMUNITY is not set in .env (needed for live readings)")
    did = dev["device_id"]
    pmap = _live_map(did)
    if ifname is not None:
        if ifname not in pmap:
            raise KeyError(f"No optic readings for {ifname}")
        pmap = {ifname: pmap[ifname]}

    oids = []
    for name, p in pmap.items():
        oids += [s["oid"] for s in p["sensors"]]
        if p["ifindex"] is not None:
            oids.append(IF_OPER_STATUS + str(p["ifindex"]))
    host = dev.get("ip") or dev.get("hostname")
    raw = snmp.get(host, SNMP_COMMUNITY, oids, port=SNMP_PORT, timeout=1.5, retries=1)

    rows = []
    for name, p in pmap.items():
        vals = {}
        for s in p["sensors"]:
            r = raw.get(s["oid"])
            vals[(s["dir"], s["lane"])] = None if r is None else round(r * s["scale"], 2)
        lanes = sorted({k[1] for k in vals if k[1] is not None})

        def pick(direction):
            v = vals.get((direction, None))
            if v is None:   # per-lane only optics: use the worst lane
                cand = [vals[(direction, l)] for l in lanes if vals.get((direction, l)) is not None]
                v = min(cand) if cand else None
            return v

        rx, tx = pick("rx"), pick("tx")
        def sensor_for(direction):   # prefer the overall sensor, else a lane sensor
            c = sorted((x for x in p["sensors"] if x["dir"] == direction),
                       key=lambda x: x["lane"] is not None)
            return c[0]["sensor"] if c else None

        srx, stx = sensor_for("rx"), sensor_for("tx")
        checks = [check(dict(sx, sensor_current=v))
                  for sx, v in ((srx, rx), (stx, tx)) if sx]
        limit_rx, limit_tx = limits(srx), limits(stx)
        sev, why = max(checks, default=(-1, "no sensors"), key=lambda c: c[0])
        st = raw.get(IF_OPER_STATUS + str(p["ifindex"])) if p["ifindex"] is not None else None
        rows.append({
            "if": name, "sev": sev, "status": SEVERITY[sev], "why": why,
            "rx": rx, "tx": tx, "rx_limits": limit_rx, "tx_limits": limit_tx,
            "link": {1: "up", 2: "down"}.get(st, "?"), "desc": p["alias"],
            "lanes": ([{"lane": l, "rx": vals.get(("rx", l)), "tx": vals.get(("tx", l))}
                       for l in lanes] if len(lanes) > 1 else []),
        })
    rows.sort(key=lambda r: (-r["sev"], natural(r["if"])))
    counts = {k: 0 for k in ("ALARM", "WARN", "OK", "N/A")}
    for r in rows:
        counts[r["status"]] += 1
    return {
        "device": {"id": did, "name": dev.get("sysName"), "location": dev.get("location"),
                   "pop": pop_of(dev.get("sysName"))},
        "ts": time.time(), "source": "snmp", "counts": counts, "ports": rows,
    }


# ---------------------------------------------------------------- CLI

def _fmt(v):
    return "   -   " if v is None else f"{v:7.2f}"


def print_device(dev, only_bad=False):
    data = device_optics(dev)
    rows = [r for r in data["ports"] if r["sev"] > 0] if only_bad else data["ports"]
    print(f"\n{dev['sysName']}  (device {dev['device_id']}, {dev.get('location') or '-'})  "
          f"polled {data['polled'] or '?'}")
    if not rows:
        print("  no optic readings" + (" in warning/alarm" if only_bad else ""))
        return
    print(f"  {'STATUS':<6} {'PORT':<14} {'RX dBm':>7} {'TX dBm':>7}  {'LINK':<5} DESCRIPTION")
    for r in rows:
        line = (f"  {r['status']:<6} {r['if']:<14} {_fmt(r['rx'])} {_fmt(r['tx'])}  "
                f"{r['link']:<5} {r['desc'][:40]}")
        if r["why"]:
            line += f"   <- {r['why']}"
        print(line)
        if r["lanes"]:
            vals = [f"{l['rx']:.2f}" for l in r["lanes"] if l["rx"] is not None]
            print("  " + " " * 21 + "lanes Rx: " + ", ".join(vals))


def watch(dev, ifname, every=2.0):
    """python optics.py lhe-1505gm-m1 --watch xe-0/0/4   (Ctrl+C to stop)"""
    print(f"LIVE {dev['sysName']} {ifname}  (direct SNMP, every {every:.0f}s, Ctrl+C to stop)")
    try:
        while True:
            t0 = time.time()
            try:
                r = live_optics(dev, ifname)["ports"][0]
                print(f"{time.strftime('%H:%M:%S')}  {r['status']:<5} Rx {_fmt(r['rx'])}  "
                      f"Tx {_fmt(r['tx'])}  link {r['link']}  {r['why']}")
            except Exception as e:
                print(f"{time.strftime('%H:%M:%S')}  error: {e}")
            time.sleep(max(0.0, every - (time.time() - t0)))
    except KeyboardInterrupt:
        pass


def main():
    if "--watch" in sys.argv:
        i = sys.argv.index("--watch")
        if i + 1 >= len(sys.argv) or len(sys.argv) < 4:
            sys.exit("usage: python optics.py <switch> --watch <port>")
        port = sys.argv[i + 1]
        rest = [a for a in sys.argv[1:] if a not in ("--watch", port)]
        devs = find_devices(rest[0]) if rest else []
        if not devs:
            sys.exit("No matching device")
        return watch(devs[0], port)
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    if not args:
        sys.exit(__doc__)
    if not TOKEN:
        sys.exit("Set LIBRENMS_TOKEN in .env or the environment first")
    devs = find_devices(args[0])
    if not devs:
        sys.exit(f"No Junos device matches '{args[0]}' (try a sysName, device_id or POP code like gm)")
    for d in devs:
        try:
            print_device(d, only_bad="--bad" in sys.argv)
        except Exception as e:
            print(f"\n{d['sysName']}: error - {e}")


if __name__ == "__main__":
    main()
