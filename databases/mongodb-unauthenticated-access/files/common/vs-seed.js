const vsdb = db.getSiblingDB("vsdemo");
vsdb.canary.insertOne({ _id: "vs-canary", token: "vs-canary-7c1e4b9a2f63", note: "seeded at first start" });
