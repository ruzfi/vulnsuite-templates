#!/usr/local/bin/python3
# Record-level check over loopback. Collection ids are random UUIDs, so the
# requests that address a collection by id cannot be fixed in the contract.
# Without an argument every request is sent with no credentials. With a token
# as the argument the anonymous and wrong-token requests must be refused and
# the same read is then repeated with the token.
import json
import sys
import urllib.error
import urllib.request

BASE = "http://127.0.0.1:8000/api/v2/tenants/default_tenant/databases/default_database"
TOKEN = sys.argv[1] if len(sys.argv) > 1 else ""


def call(path, body=None, token=""):
    headers = {"Content-Type": "application/json"}
    if token:
        headers["Authorization"] = "Bearer " + token
    data = None if body is None else json.dumps(body).encode()
    req = urllib.request.Request(BASE + path, data=data, headers=headers)
    try:
        with urllib.request.urlopen(req, timeout=30) as resp:
            return resp.status, json.loads(resp.read())
    except urllib.error.HTTPError as err:
        try:
            return err.code, json.loads(err.read())
        except ValueError:
            return err.code, {}


def refused(label, status, body):
    print("%s: refused status=%d error=%s" % (label, status, body.get("error")))


def read_marker(label, cid, token=""):
    status, body = call("/collections/%s/get" % cid,
                        {"ids": ["marker"], "include": ["documents", "metadatas"]}, token)
    if status != 200:
        refused(label, status, body)
        return
    print("%s: ok document=%s source=%s" % (label, body["documents"][0], body["metadatas"][0]["source"]))


RECORD = {
    "ids": ["vsprobe-1"],
    "embeddings": [[0.9, 0.8, 0.7]],
    "documents": ["written without credentials"],
}

status, body = call("/collections/vsdemo")
if status == 200:
    demo = body["id"]
    print("anonymous resolve: ok name=%s dimension=%s" % (body["name"], body["dimension"]))
else:
    refused("anonymous resolve", status, body)
    status, body = call("/collections/vsdemo", token=TOKEN)
    if status != 200:
        sys.exit("cannot resolve vsdemo with the token: %d" % status)
    demo = body["id"]

read_marker("anonymous read", demo)

status, body = call("/collections/%s/query" % demo,
                    {"query_embeddings": [[0.1, 0.2, 0.3]], "n_results": 1, "include": ["documents"]})
if status == 200:
    print("anonymous query: ok nearest=%s document=%s" % (body["ids"][0][0], body["documents"][0][0]))
else:
    refused("anonymous query", status, body)

status, body = call("/collections/vsprobe")
if status == 200:
    probe = body["id"]
    status, body = call("/collections/%s/add" % probe, RECORD)
    count = call("/collections/%s/count" % probe)[1]
    back = call("/collections/%s/get" % probe, {"ids": ["vsprobe-1"], "include": ["documents"]})[1]
    print("anonymous write: status=%d count=%s document=%s" % (status, count, back["documents"][0]))
    status, body = call("/collections/%s/delete" % probe, {"ids": ["vsprobe-1"]})
    count = call("/collections/%s/count" % probe)[1]
    print("anonymous delete: status=%d count=%s" % (status, count))
elif TOKEN:
    status, body = call("/collections/%s/add" % demo, RECORD)
    refused("anonymous write", status, body)
    status, body = call("/collections/%s/delete" % demo, {"ids": ["vsprobe-1"]})
    refused("anonymous delete", status, body)
else:
    sys.exit("collection vsprobe is missing")

if not TOKEN:
    print("token: skipped, authentication is not enabled")
    sys.exit(0)

read_marker("wrong token read", demo, "vs-wrong-token")
read_marker("token read", demo, TOKEN)
status, body = call("/collections/%s/count" % demo, token=TOKEN)
print("token count: status=%d count=%s" % (status, body))
