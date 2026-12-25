#!/usr/local/bin/python3
# Seeds one collection with one canary record through the HTTP API over
# loopback. Sends the token when the state configures one.
import json
import os
import sys
import urllib.request

BASE = "http://127.0.0.1:8000/api/v2/tenants/default_tenant/databases/default_database"
TOKEN = os.environ.get("CHROMA_SERVER_AUTHN_CREDENTIALS", "")


def call(path, body=None):
    headers = {"Content-Type": "application/json"}
    if TOKEN:
        headers["Authorization"] = "Bearer " + TOKEN
    data = None if body is None else json.dumps(body).encode()
    req = urllib.request.Request(BASE + path, data=data, headers=headers)
    with urllib.request.urlopen(req, timeout=30) as resp:
        return json.loads(resp.read())


coll = call("/collections", {
    "name": "vsdemo",
    "metadata": {"source": "seed", "token": "vs-canary-4e7a1c9b62d0"},
    "get_or_create": True,
})
call("/collections/%s/upsert" % coll["id"], {
    "ids": ["marker"],
    "embeddings": [[0.1, 0.2, 0.3]],
    "documents": ["vs-record-8d3f5b0a71c6"],
    "metadatas": [{"source": "seed"}],
})
got = call("/collections/%s/get" % coll["id"], {"ids": ["marker"], "include": ["documents"]})
if got["documents"] != ["vs-record-8d3f5b0a71c6"]:
    sys.exit("seed check failed")
