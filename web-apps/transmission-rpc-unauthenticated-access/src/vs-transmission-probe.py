#!/usr/bin/python3
import argparse
import base64
import hashlib
import json
import os
import pwd
import secrets
import socket
import stat
import time
import urllib.error
import urllib.request

DOWNLOAD_DIR = "/srv/downloads"
PAYLOAD_NAME = "vs-transmission-payload"
PAYLOAD = os.path.join(DOWNLOAD_DIR, PAYLOAD_NAME)
SCRIPT = "/tmp/vs-transmission-done"
MARKER = "/tmp/vs-transmission-marker"
PASSWORD_FILE = "/var/lib/vs-transmission/rpc-password"
FOREIGN_HOST = "vs-foreign-host.example"
CANARY = "vs-transmission-canary-" + secrets.token_hex(8)


def bencode(value):
    if isinstance(value, int):
        return b"i%de" % value
    if isinstance(value, str):
        value = value.encode()
    if isinstance(value, bytes):
        return b"%d:%s" % (len(value), value)
    if isinstance(value, dict):
        return b"d" + b"".join(bencode(k) + bencode(value[k]) for k in sorted(value)) + b"e"
    raise TypeError(type(value))


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--auth", action="store_true")
    args = parser.parse_args()

    address = socket.gethostbyname(socket.gethostname())
    base = "http://%s:9091" % address
    headers = {"Host": FOREIGN_HOST}
    if args.auth:
        with open(PASSWORD_FILE) as fh:
            credentials = "admin:" + fh.read().strip()
        headers["Authorization"] = "Basic " + base64.b64encode(credentials.encode()).decode()

    def fetch(path, body=None, extra=None):
        request = urllib.request.Request(base + path, data=body, headers=dict(headers, **(extra or {})))
        try:
            with urllib.request.urlopen(request, timeout=10) as response:
                return response.status, response.headers, response.read()
        except urllib.error.HTTPError as error:
            return error.code, error.headers, error.read()

    session = {}

    def call(method, arguments=None):
        body = json.dumps({"method": method, "arguments": arguments or {}}).encode()
        status, _, data = fetch("/transmission/rpc", body, session)
        if status != 200:
            return None, "%d %s" % (status, "Unauthorized" if b"Unauthorized" in data else "refused")
        reply = json.loads(data)
        if reply.get("result") != "success":
            return None, "200 " + str(reply.get("result"))
        return reply.get("arguments", {}), "200"

    print("client: " + ("admin with the generated password" if args.auth else "anonymous"))
    print("target: non-loopback %s, Host header %s" % ("no" if address.startswith("127.") else "yes", FOREIGN_HOST))

    status, _, data = fetch("/transmission/web/")
    print("web-ui: %d%s" % (status, " Transmission Web Interface" if b"<title>Transmission Web Interface</title>" in data else ""))

    status, reply_headers, _ = fetch("/transmission/rpc", b"{}")
    token = reply_headers.get("X-Transmission-Session-Id")
    if token:
        session["X-Transmission-Session-Id"] = token
    print("session-id: %d %s" % (status, "issued" if token else "not issued"))

    original, status = call("session-get")
    if original:
        print(
            "session-get: %s version %s, download-dir %s, script-torrent-done-enabled %s"
            % (
                status,
                original["version"].split(" ")[0],
                original["download-dir"],
                str(original["script-torrent-done-enabled"]).lower(),
            )
        )
    else:
        print("session-get: " + status)

    for path in (PAYLOAD, SCRIPT, MARKER):
        if os.path.lexists(path):
            os.remove(path)
    content = (CANARY + "\n").encode()
    with open(PAYLOAD, "wb") as fh:
        fh.write(content)
    with open(SCRIPT, "w") as fh:
        fh.write('#!/bin/sh\nprintf \'%s %s %s\\n\' "$(id -un)" "$TR_TORRENT_NAME" "$(cat "$TR_TORRENT_DIR/$TR_TORRENT_NAME")" > ' + MARKER + "\n")
    os.chmod(SCRIPT, 0o755)

    result, status = call(
        "session-set",
        {"script-torrent-done-enabled": True, "script-torrent-done-filename": SCRIPT},
    )
    print("session-set: " + status + (" script-torrent-done-filename accepted" if result is not None else ""))

    current, status = call("session-get", {"fields": ["script-torrent-done-enabled", "script-torrent-done-filename"]})
    if current:
        print(
            "read-back: %s script-torrent-done-enabled %s, script-torrent-done-filename %s"
            % (status, str(current["script-torrent-done-enabled"]).lower(), current["script-torrent-done-filename"])
        )
    else:
        print("read-back: " + status)

    info = {
        "length": len(content),
        "name": PAYLOAD_NAME,
        "piece length": 16384,
        "pieces": hashlib.sha1(content).digest(),
        "private": 1,
    }
    metainfo = bencode({"created by": "vs-transmission-probe", "info": info})
    result, status = call(
        "torrent-add",
        {"metainfo": base64.b64encode(metainfo).decode(), "download-dir": DOWNLOAD_DIR, "paused": False},
    )
    added = (result or {}).get("torrent-added")
    print("torrent-add: " + status + (" added " + added["name"] if added else ""))

    if added:
        deadline = time.time() + 30
        while time.time() < deadline and not os.path.isfile(MARKER):
            time.sleep(0.2)
        time.sleep(0.3)
        result, status = call("torrent-get", {"ids": [added["id"]], "fields": ["percentDone", "trackerStats", "peersConnected"]})
        torrent = result["torrents"][0] if result and result.get("torrents") else None
        if torrent:
            print(
                "torrent: %d%% done, %d trackers, %d peers"
                % (round(torrent["percentDone"] * 100), len(torrent["trackerStats"]), torrent["peersConnected"])
            )
        else:
            print("torrent: " + status)
    else:
        time.sleep(3)

    if os.path.isfile(MARKER):
        with open(MARKER) as fh:
            line = fh.read().strip()
        owner = pwd.getpwuid(os.stat(MARKER).st_uid).pw_name
        expected = "%s %s %s" % (owner, PAYLOAD_NAME, CANARY)
        print("marker: %s written by the done script as %s, %s" % (MARKER, owner, "holds the canary" if line == expected else "has other content"))
    else:
        print("marker: absent")

    if added:
        result, status = call("torrent-remove", {"ids": [added["id"]], "delete-local-data": False})
        print("torrent-remove: " + status)
    if original:
        result, status = call(
            "session-set",
            {
                "script-torrent-done-enabled": original["script-torrent-done-enabled"],
                "script-torrent-done-filename": original["script-torrent-done-filename"],
            },
        )
        print("restore: " + status)
    for path in (PAYLOAD, SCRIPT, MARKER):
        if os.path.lexists(path):
            os.remove(path)

    left = [n for n in os.listdir("/tmp") if n.startswith("vs-transmission")]
    left += os.listdir(DOWNLOAD_DIR)
    final, status = call("session-get", {"fields": ["script-torrent-done-enabled", "script-torrent-done-filename"]})
    listing, _ = call("torrent-get", {"fields": ["id"]})
    if final is not None and listing is not None:
        if final["script-torrent-done-enabled"] or final["script-torrent-done-filename"] or listing["torrents"]:
            left.append("daemon-state")
    print("cleanup: " + ("nothing left" if not left else "left " + ",".join(sorted(left))))


if __name__ == "__main__":
    main()
