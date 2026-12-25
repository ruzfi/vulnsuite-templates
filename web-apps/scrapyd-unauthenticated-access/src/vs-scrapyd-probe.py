#!/usr/local/bin/python
import argparse
import base64
import glob
import json
import os
import shutil
import socket
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.parse
import urllib.request

PROJECT = "vsprobe"
SPIDER = "marker"
MARKER = "/tmp/vs-scrapyd-marker"
SOURCE = "/opt/vsprobe"
STATE = "/var/lib/scrapyd"


def build_egg(workdir):
    tree = os.path.join(workdir, "src")
    shutil.copytree(SOURCE, tree)
    subprocess.run(
        [sys.executable, "setup.py", "-q", "bdist_egg", "-d", workdir],
        cwd=tree,
        check=True,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
    )
    with open(glob.glob(os.path.join(workdir, "*.egg"))[0], "rb") as fh:
        return fh.read()


def multipart(fields, egg):
    boundary = "vsboundary7c1e5a0d93f24b68"
    parts = []
    for name, value in fields.items():
        parts.append(
            ('--%s\r\nContent-Disposition: form-data; name="%s"\r\n\r\n%s\r\n' % (boundary, name, value)).encode()
        )
    parts.append(
        (
            '--%s\r\nContent-Disposition: form-data; name="egg"; filename="vsprobe.egg"\r\n'
            "Content-Type: application/octet-stream\r\n\r\n" % boundary
        ).encode()
        + egg
        + b"\r\n"
    )
    parts.append(("--%s--\r\n" % boundary).encode())
    return b"".join(parts), "multipart/form-data; boundary=" + boundary


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--user", default="")
    parser.add_argument("--password", default="")
    args = parser.parse_args()

    address = socket.gethostbyname(socket.gethostname())
    base = "http://%s:6800/" % address

    def call(path, data=None, content_type=None):
        headers = {}
        if args.user:
            pair = "%s:%s" % (args.user, args.password)
            headers["Authorization"] = "Basic " + base64.b64encode(pair.encode()).decode()
        if content_type:
            headers["Content-Type"] = content_type
        request = urllib.request.Request(base + path, data=data, headers=headers)
        try:
            with urllib.request.urlopen(request, timeout=30) as response:
                return response.status, json.load(response)
        except urllib.error.HTTPError as error:
            realm = error.headers.get("WWW-Authenticate", "")
            return error.code, {"challenge": realm.split(" ")[0].lower()}

    def show(label, status, reply, detail):
        if status == 200 and reply.get("status") == "ok":
            print("%s: 200 %s" % (label, detail(reply)))
        elif status == 401:
            print("%s: 401 %s challenge" % (label, reply.get("challenge") or "no"))
        else:
            print("%s: %d %s" % (label, status, reply.get("message", "")))
        return status == 200 and reply.get("status") == "ok"

    def form(**fields):
        return urllib.parse.urlencode(fields).encode()

    print("client: " + ("basic auth" if args.user else "anonymous"))
    print("target: non-loopback " + ("no" if address.startswith("127.") else "yes"))

    status, reply = call("daemonstatus.json")
    show("daemonstatus", status, reply, lambda r: "node up")

    status, reply = call("listprojects.json")
    show("listprojects", status, reply, lambda r: "%d projects" % len(r["projects"]))

    if os.path.lexists(MARKER):
        os.remove(MARKER)
    with tempfile.TemporaryDirectory() as workdir:
        egg = build_egg(workdir)
    body, content_type = multipart({"project": PROJECT, "version": "1"}, egg)
    status, reply = call("addversion.json", body, content_type)
    uploaded = show("addversion", status, reply, lambda r: "%d spider" % r["spiders"])

    status, reply = call("schedule.json", form(project=PROJECT, spider=SPIDER))
    scheduled = show("schedule", status, reply, lambda r: "job accepted")
    jobid = reply.get("jobid") if scheduled else None

    if jobid:
        state = "unknown"
        deadline = time.time() + 45
        while time.time() < deadline:
            status, reply = call("listjobs.json?project=" + PROJECT)
            if status != 200:
                state = str(status)
                break
            if any(job["id"] == jobid for job in reply.get("finished", [])):
                state = "finished"
                break
            time.sleep(0.5)
        print("job: " + state)
    else:
        time.sleep(4)

    if os.path.isfile(MARKER):
        with open(MARKER) as fh:
            print("marker: " + fh.read().strip())
        os.remove(MARKER)
    else:
        print("marker: absent")

    if uploaded:
        status, reply = call("delproject.json", form(project=PROJECT))
        show("delproject", status, reply, lambda r: "deleted")
    shutil.rmtree(os.path.join(STATE, "logs", PROJECT), ignore_errors=True)
    eggs = os.path.join(STATE, "eggs")
    left = sorted(os.listdir(eggs)) if os.path.isdir(eggs) else []
    if os.path.lexists(MARKER):
        left.append(MARKER)
    print("cleanup: " + ("nothing left" if not left else "left " + ",".join(left)))


if __name__ == "__main__":
    main()
