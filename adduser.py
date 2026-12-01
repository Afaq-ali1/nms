#!/usr/bin/env python3
"""
Manage app logins (stored hashed in users.json).

  python3 adduser.py add ali "Ali Raza"     # asks for a password
  python3 adduser.py delete ali
  python3 adduser.py list
"""
import getpass
import json
import os
import sys
from pathlib import Path

USERS_FILE = Path(__file__).resolve().parent / "users.json"
os.environ.setdefault("APP_SECRET", "x" * 16)        # not needed here; lets server import
os.environ.setdefault("LIBRENMS_TOKEN", "unused")
from server import hash_password  # noqa: E402


def load():
    return json.loads(USERS_FILE.read_text(encoding="utf-8")) if USERS_FILE.exists() else {}


def save(users):
    USERS_FILE.write_text(json.dumps(users, indent=2), encoding="utf-8")


def main():
    if len(sys.argv) < 2 or sys.argv[1] not in ("add", "delete", "list"):
        sys.exit(__doc__)
    users = load()
    cmd = sys.argv[1]
    if cmd == "list":
        for u, rec in sorted(users.items()):
            print(f"{u:<20} {rec.get('name', '')}")
        return
    if len(sys.argv) < 3:
        sys.exit(__doc__)
    username = sys.argv[2].strip().lower()
    if cmd == "delete":
        if users.pop(username, None) is None:
            sys.exit(f"No user {username}")
        save(users)
        print(f"Deleted {username} (their app session stops working immediately)")
        return
    name = sys.argv[3] if len(sys.argv) > 3 else username
    pw = getpass.getpass(f"Password for {username}: ")
    if len(pw) < 6:
        sys.exit("Password must be at least 6 characters")
    if pw != getpass.getpass("Repeat password: "):
        sys.exit("Passwords do not match")
    salt, digest = hash_password(pw)
    users[username] = {"name": name, "salt": salt, "hash": digest}
    save(users)
    print(f"Saved user {username}")


if __name__ == "__main__":
    main()
