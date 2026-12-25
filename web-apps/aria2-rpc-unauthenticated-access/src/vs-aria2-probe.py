#!/usr/bin/python3
import argparse
import http.server
import json
import os
import pwd
import secrets
import socket
import threading
import time
import urllib.error
import urllib.request

MARKER_DIR = "/tmp"
MARKER_NAME = "vs-aria2-marker"
MARKER = os.path.join(MARKER_DIR, MARKER_NAME)
CANARY = ("vs-aria2-canary-" + secrets.token_hex(8) + "\n").encode()
SEEN = []


class Canary(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        SEEN.append(self.headers.get("User-Agent", ""))
        self.send_response(200)
        self.send_header("Content-Type", "text/plain")
        self.send_header("Content-Length", str(len(CANARY)))
        self.end_headers()
        self.wfile.write(CANARY)

    def log_message(self, *args):
        pass


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--token", default="")
    args = parser.parse_args()

    address = socket.gethostbyname(socket.gethostname())
    url = "http://%s:6800/jsonrpc" % address

    def call(method, *params, token=True):
        params = list(params)
        if token and args.token:
            params.insert(0, "token:" + args.token)
        body = json.dumps(
            {"jsonrpc": "2.0", "id": "vs", "method": method, "params": params}
        ).encode()
        request = urllib.request.Request(
            url, data=body, headers={"Content-Type": "application/json"}
        )
        try:
            with urllib.request.urlopen(request, timeout=10) as response:
                status, reply = response.status, json.load(response)
        except urllib.error.HTTPError as error:
            status, reply = error.code, json.load(error)
        if "error" in reply:
            return None, "%d error %s %s" % (
                status,
                reply["error"].get("code"),
                reply["error"].get("message"),
            )
        return reply["result"], "%d" % status

    listener = http.server.HTTPServer(("127.0.0.1", 0), Canary)
    threading.Thread(target=listener.serve_forever, daemon=True).start()
    canary_url = "http://127.0.0.1:%d/canary.txt" % listener.server_address[1]

    print("client: " + ("token" if args.token else "anonymous"))
    print("target: non-loopback " + ("no" if address.startswith("127.") else "yes"))

    result, status = call("system.listMethods", token=False)
    print("listMethods: " + (status + " aria2.addUri listed" if result and "aria2.addUri" in result else status))

    result, status = call("aria2.getVersion")
    print("getVersion: " + (status + " " + result["version"] if result else status))

    result, status = call("aria2.getGlobalOption")
    print("download-dir: " + (status + " " + result["dir"] if result else status))

    if os.path.lexists(MARKER):
        os.remove(MARKER)
    gid, status = call("aria2.addUri", [canary_url], {"dir": MARKER_DIR, "out": MARKER_NAME})
    print("addUri: " + (status + " accepted" if gid else status))

    if gid:
        state = "unknown"
        deadline = time.time() + 20
        while time.time() < deadline:
            result, status = call("aria2.tellStatus", gid, ["status"])
            state = result["status"] if result else status
            if state in ("complete", "error", "removed"):
                break
            time.sleep(0.2)
        print("download: " + state)
    else:
        time.sleep(3)

    if SEEN:
        print("listener: fetched by " + SEEN[0])
    else:
        print("listener: no request")

    if os.path.isfile(MARKER):
        with open(MARKER, "rb") as fh:
            content = fh.read()
        owner = pwd.getpwuid(os.stat(MARKER).st_uid).pw_name
        print("marker: %s %s, owner %s" % (MARKER, "holds the canary" if content == CANARY else "has other content", owner))
    else:
        print("marker: absent")

    if gid:
        result, status = call("aria2.removeDownloadResult", gid)
        print("removeDownloadResult: " + (status + " " + result if result else status))
    for path in (MARKER, MARKER + ".aria2"):
        if os.path.lexists(path):
            os.remove(path)
    left = [n for n in os.listdir(MARKER_DIR) if n.startswith(MARKER_NAME)]
    left += os.listdir("/srv/downloads")
    print("cleanup: " + ("nothing left" if not left else "left " + ",".join(sorted(left))))


if __name__ == "__main__":
    main()
