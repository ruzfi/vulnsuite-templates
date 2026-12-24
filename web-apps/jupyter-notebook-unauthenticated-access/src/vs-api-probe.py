#!/usr/local/bin/python
import argparse
import http.cookiejar
import json
import os
import time
import urllib.error
import urllib.request

BASE = "http://127.0.0.1:8888"


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None


def children_of_server():
    me = os.getpid()
    count = 0
    for entry in os.listdir("/proc"):
        if not entry.isdigit() or int(entry) == me:
            continue
        try:
            with open(f"/proc/{entry}/stat") as fh:
                stat = fh.read()
        except OSError:
            continue
        fields = stat.rsplit(")", 1)[1].split()
        if fields[0] != "Z" and fields[1] == "1":
            count += 1
    return count


def wait_children(expected):
    deadline = time.time() + 10
    while time.time() < deadline:
        if children_of_server() == expected:
            return True
        time.sleep(0.2)
    return False


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--token", default="")
    args = parser.parse_args()

    jar = http.cookiejar.CookieJar()
    opener = urllib.request.build_opener(
        NoRedirect, urllib.request.HTTPCookieProcessor(jar)
    )

    def call(method, path, body=None):
        headers = {}
        if args.token:
            headers["Authorization"] = "token " + args.token
        else:
            for cookie in jar:
                if cookie.name == "_xsrf":
                    headers["X-XSRFToken"] = cookie.value
        data = None
        if body is not None:
            data = json.dumps(body).encode()
            headers["Content-Type"] = "application/json"
        req = urllib.request.Request(BASE + path, data=data, headers=headers, method=method)
        try:
            resp = opener.open(req, timeout=10)
        except urllib.error.HTTPError as err:
            resp = err
        raw = resp.read().decode("utf-8", "replace")
        try:
            parsed = json.loads(raw)
        except ValueError:
            parsed = None
        return resp.status, resp.headers, parsed

    who = "token" if args.token else "anonymous"
    print(f"client: {who}")

    status, headers, _ = call("GET", "/tree")
    location = headers.get("Location", "")
    if status == 200:
        print("tree: 200 page served")
    else:
        print(f"tree: {status} location={location}")
    if not args.token:
        call("GET", "/login")
        has_xsrf = any(cookie.name == "_xsrf" for cookie in jar)
        print("xsrf-cookie: " + ("held" if has_xsrf else "missing"))

    status, _, parsed = call("GET", "/api/contents")
    if status == 200 and isinstance(parsed, dict) and parsed.get("type") == "directory":
        print("contents: 200 directory model")
    else:
        message = parsed.get("message") if isinstance(parsed, dict) else None
        print(f"contents: {status} message={message}")

    baseline = children_of_server()
    status, _, parsed = call("GET", "/api/terminals")
    before = len(parsed) if isinstance(parsed, list) else None
    if status == 200 and before is not None:
        print("terminals-before: 200 listed")
    else:
        message = parsed.get("message") if isinstance(parsed, dict) else None
        print(f"terminals-before: {status} message={message}")

    status, _, parsed = call("POST", "/api/terminals", {})
    name = parsed.get("name") if isinstance(parsed, dict) else None
    if status == 200 and name:
        print("terminal-create: 200 created")
        print("shell-process: " + ("spawned" if wait_children(baseline + 1) else "not seen"))
        status, _, parsed = call("GET", "/api/terminals")
        listed = isinstance(parsed, list) and any(t.get("name") == name for t in parsed)
        print("terminal-listed: " + ("yes" if listed else "no"))
        status, _, _ = call("DELETE", "/api/terminals/" + name)
        print(f"terminal-delete: {status}")
        print("shell-process: " + ("gone" if wait_children(baseline) else "still running"))
        status, _, parsed = call("GET", "/api/terminals")
        left = len(parsed) if isinstance(parsed, list) else None
        print("terminals-after: " + ("same as before" if left == before else "changed"))
    else:
        message = parsed.get("message") if isinstance(parsed, dict) else None
        print(f"terminal-create: {status} message={message}")
        time.sleep(1)
        spawned = children_of_server() != baseline
        print("shell-process: " + ("spawned" if spawned else "none spawned"))


if __name__ == "__main__":
    main()
