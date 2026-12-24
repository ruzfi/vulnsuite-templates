const os = require("os");

function externalAddress() {
  for (const list of Object.values(os.networkInterfaces())) {
    for (const a of list) {
      if (a.family === "IPv4" && !a.internal) return a.address;
    }
  }
  throw new Error("no non-loopback IPv4 address");
}

function attempt(label, fn) {
  try {
    print(label + ": ok " + fn());
  } catch (e) {
    print(label + ": error code=" + e.code + " codeName=" + e.codeName);
  }
}

function exercise(prefix, conn, write) {
  attempt(prefix + " listDatabases", () => {
    const res = conn.getDB("admin").runCommand({ listDatabases: 1, nameOnly: true });
    if (!res.ok) throw res;
    return "names=" + res.databases.map((d) => d.name).sort().join(",");
  });
  attempt(prefix + " find", () => {
    const doc = conn.getDB("vsdemo").canary.findOne({ _id: "vs-canary" });
    return "token=" + (doc ? doc.token : "none");
  });
  if (!write) return;
  attempt(prefix + " write", () => {
    const coll = conn.getDB("vsdemo").vsprobe;
    coll.insertOne({ _id: "vs-probe", value: 1337 });
    const back = coll.findOne({ _id: "vs-probe" });
    const removed = coll.deleteOne({ _id: "vs-probe" }).deletedCount;
    coll.drop();
    return "readback=" + back.value + " deleted=" + removed;
  });
}

const host = externalAddress() + ":27017";
print("target: non-loopback " + (host.startsWith("127.") ? "no" : "yes"));

exercise("unauth", new Mongo("mongodb://" + host + "/?directConnection=true"), true);

const user = process.env.MONGO_INITDB_ROOT_USERNAME;
const pass = process.env.MONGO_INITDB_ROOT_PASSWORD;
if (user && pass) {
  const uri = "mongodb://" + encodeURIComponent(user) + ":" + encodeURIComponent(pass) + "@" + host + "/?authSource=admin&directConnection=true";
  exercise("auth", new Mongo(uri), false);
  attempt("auth leftovers", () => "vsprobe=" + new Mongo(uri).getDB("vsdemo").vsprobe.countDocuments({}));
} else {
  print("auth: skipped, no credentials configured");
}
