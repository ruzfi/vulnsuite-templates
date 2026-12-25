const { MongoClient } = require('/app/node_modules/mongodb');

(async () => {
  const client = new MongoClient(process.env.ME_CONFIG_MONGODB_URL, { serverSelectionTimeoutMS: 30000 });
  await client.connect();
  await client.db('vsdb').collection('canary').updateOne(
    { _id: 'vs-canary' },
    { $set: { marker: 'vs-canary-4f1c9a7e52d0', owner: 'vulnsuite' } },
    { upsert: true },
  );
  const n = await client.db('vsdb').collection('canary').countDocuments({});
  await client.close();
  console.log(`seeded vsdb.canary documents=${n}`);
})().catch((e) => { console.error(e); process.exit(1); });
