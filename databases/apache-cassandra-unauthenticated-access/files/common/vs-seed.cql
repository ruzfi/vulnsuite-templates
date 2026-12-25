CREATE KEYSPACE IF NOT EXISTS vsdemo WITH replication = {'class': 'SimpleStrategy', 'replication_factor': 1};
CREATE TABLE IF NOT EXISTS vsdemo.canary (id int PRIMARY KEY, secret text);
CREATE TABLE IF NOT EXISTS vsdemo.scratch (id text PRIMARY KEY, note text);
INSERT INTO vsdemo.canary (id, secret) VALUES (1, 'vs-canary-9c41e7a2b05d');
