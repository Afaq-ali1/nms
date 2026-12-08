"""
server.py - API for the KKN Optics mobile app.

Runs on a server the phones can reach over the company VPN. It holds the LibreNMS
token; techs log in with their own username/password (see adduser.py).

Settings (.env next to this file, or environment):
  LIBRENMS_URL=https://librenms.kkn.com.pk/api/v0
  LIBRENMS_TOKEN=...
  APP_SECRET=<long random string>      # signs login sessions
  APP_TOKEN_HOURS=12                   # how long a login lasts (optional)

Run:
  pip install -r requirements.txt
  uvicorn server:app --host 0.0.0.0 --port 8000
"""
import base64
import hashlib
import hmac
import json
import os
import time
from pathlib import Path

from fastapi import Depends, FastAPI, HTTPException
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from pydantic import BaseModel

import optics  # also loads .env

HERE = Path(__file__).resolve().parent
USERS_FILE = HERE / "users.json"
POP_NAMES_FILE = HERE / "pop_names.json"
SECRET = os.environ.get("APP_SECRET", "")
TOKEN_HOURS = float(os.environ.get("APP_TOKEN_HOURS", "12"))

if len(SECRET) < 16:
    raise SystemExit("Set APP_SECRET in .env (a random string of 16+ characters)")
if not optics.TOKEN:
    raise SystemExit("Set LIBRENMS_TOKEN in .env")

app = FastAPI(title="KKN Optics API")


# ---------------------------------------------------------------- users & sessions

def load_json(path, default):
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except FileNotFoundError:
        return default


def hash_password(password, salt=None):
    salt = salt or os.urandom(16).hex()
    digest = hashlib.pbkdf2_hmac("sha256", password.encode(), bytes.fromhex(salt), 200_000).hex()
    return salt, digest


def _sign(payload):
    return hmac.new(SECRET.encode(), payload.encode(), hashlib.sha256).hexdigest()


def make_token(username):
    payload = f"{username}|{int(time.time() + TOKEN_HOURS * 3600)}"
    return base64.urlsafe_b64encode(f"{payload}|{_sign(payload)}".encode()).decode()


bearer = HTTPBearer(auto_error=False)  # also adds the "Authorize" button in /docs


def current_user(creds: HTTPAuthorizationCredentials | None = Depends(bearer)):
    if creds is None:
        raise HTTPException(401, "Not logged in")
    try:
        raw = base64.urlsafe_b64decode(creds.credentials.strip()).decode()
        username, exp, sig = raw.rsplit("|", 2)
    except Exception:
        raise HTTPException(401, "Not logged in")
    if not hmac.compare_digest(sig, _sign(f"{username}|{exp}")) or time.time() > int(exp):
        raise HTTPException(401, "Session expired, please log in again")
    if username not in load_json(USERS_FILE, {}):
        raise HTTPException(401, "User no longer exists")
    return username


class Login(BaseModel):
    username: str
    password: str


@app.post("/api/login")
def login(body: Login):
    users = load_json(USERS_FILE, {})
    rec = users.get(body.username.strip().lower())
    if not rec or not hmac.compare_digest(hash_password(body.password, rec["salt"])[1], rec["hash"]):
        time.sleep(1)  # slow down password guessing
        raise HTTPException(401, "Wrong username or password")
    return {"token": make_token(body.username.strip().lower()),
            "name": rec.get("name") or body.username, "hours": TOKEN_HOURS}


# ---------------------------------------------------------------- data

def librenms(fn, *args, **kw):
    try:
        return fn(*args, **kw)
    except HTTPException:
        raise
    except Exception as e:
        raise HTTPException(502, f"LibreNMS error: {e}")


def device_by_id(device_id):
    for d in librenms(optics.list_devices):
        if d["device_id"] == device_id:
            return d
    raise HTTPException(404, "Device not found")


@app.get("/api/health")
def health():
    return {"ok": True}


@app.get("/api/pops")
def pops(user: str = Depends(current_user)):
    names = load_json(POP_NAMES_FILE, {})
    groups = {}
    for d in librenms(optics.list_devices):
        code = optics.pop_of(d.get("sysName"))
        if code:
            groups.setdefault(code, 0)
            groups[code] += 1
    return [{"code": c, "name": names.get(c, ""), "devices": n} for c, n in sorted(groups.items())]


@app.get("/api/pops/{code}/devices")
def pop_devices(code: str, user: str = Depends(current_user)):
    devs = [d for d in librenms(optics.list_devices)
            if (optics.pop_of(d.get("sysName")) or "") == code.upper()]
    return [{"id": d["device_id"], "name": d.get("sysName"), "location": d.get("location"),
             "ip": d.get("hostname")} for d in sorted(devs, key=lambda d: d.get("sysName") or "")]


@app.get("/api/devices/{device_id}/optics")
def device_optics(device_id: int, refresh: bool = False, user: str = Depends(current_user)):
    return librenms(optics.device_optics, device_by_id(device_id), refresh=refresh)


@app.get("/api/devices/{device_id}/live")
def device_live(device_id: int, port: str | None = None, user: str = Depends(current_user)):
    """LIVE reading straight from the switch (SNMP), not the 5-minute LibreNMS poll.

    port=xe-0/0/4 reads one interface (fast, use it for the live screen);
    without port, every optic interface on the device.
    """
    dev = device_by_id(device_id)
    try:
        return optics.live_optics(dev, port)
    except KeyError as e:
        raise HTTPException(404, str(e.args[0]))
    except HTTPException:
        raise
    except Exception as e:
        raise HTTPException(502, f"Live read failed: {e}")
