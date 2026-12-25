#!/usr/bin/env python3
import io
import json
import re
import sys
import urllib.error
import urllib.parse
import urllib.request
import zipfile

BASE = "http://127.0.0.1:8069"
DB = "vsdb"


def rpc(path, params):
    req = urllib.request.Request(
        BASE + path,
        data=json.dumps({"jsonrpc": "2.0", "method": "call", "params": params}).encode(),
        headers={"Content-Type": "application/json"},
    )
    with urllib.request.urlopen(req, timeout=60) as resp:
        return json.load(resp)


def config_line():
    from odoo.tools import config
    config.parse_config(["-c", "/etc/odoo/odoo.conf"])
    print("config: list_db=%s master_password_is_admin=%s" % (
        bool(config["list_db"]), bool(config.verify_admin_password("admin"))))


def list_line():
    out = rpc("/web/database/list", {})
    if "result" in out:
        print("list: %s" % json.dumps(out["result"]))
    else:
        print("list: refused (%s)" % out["error"]["data"]["name"])


def backup_line(master_pwd):
    body = urllib.parse.urlencode(
        {"master_pwd": master_pwd, "name": DB, "backup_format": "zip"}).encode()
    try:
        with urllib.request.urlopen(BASE + "/web/database/backup", data=body, timeout=120) as resp:
            disposition = resp.headers.get("Content-Disposition", "")
            data = resp.read()
    except urllib.error.HTTPError as exc:
        print("backup: refused (HTTP %d)" % exc.code)
        return
    if data[:4] != b"PK\x03\x04":
        found = re.search(rb"Database backup error: ([^<]*)<", data)
        print("backup: refused (%s)" % (found.group(1).decode().strip() if found else "no archive"))
        return
    archive = zipfile.ZipFile(io.BytesIO(data))
    names = archive.namelist()
    manifest = json.loads(archive.read("manifest.json"))
    dump = archive.read("dump.sql")
    filestore = [n for n in names if n.startswith("filestore/") and not n.endswith("/")]
    note = sum(1 for n in filestore if archive.read(n) == b"vulnsuite seeded attachment 5f2c81d9\n")
    print("backup: zip archive, attachment=%s, manifest db_name=%s version=%s, "
          "dump.sql res_users=%s, filestore seeded_note=%d" % (
              "yes" if re.search(r"%s_[0-9_-]+\.zip" % DB, disposition) else "no",
              manifest.get("db_name"), manifest.get("version"),
              "yes" if b"CREATE TABLE public.res_users" in dump else "no", note))


def login_line(password):
    out = rpc("/web/session/authenticate", {"db": DB, "login": "admin", "password": password})
    if out.get("result", {}).get("uid"):
        print("login: admin uid=%d is_admin=%s" % (out["result"]["uid"], out["result"]["is_admin"]))
    else:
        print("login: refused (%s)" % out.get("error", {}).get("data", {}).get("name", "no uid"))


config_line()
list_line()
backup_line(sys.argv[1])
login_line(sys.argv[2])
