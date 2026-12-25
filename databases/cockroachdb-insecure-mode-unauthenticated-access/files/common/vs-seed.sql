CREATE DATABASE IF NOT EXISTS vsdemo;
CREATE TABLE IF NOT EXISTS vsdemo.canary (id INT PRIMARY KEY, source STRING NOT NULL, token STRING NOT NULL);
UPSERT INTO vsdemo.canary (id, source, token) VALUES (1, 'seed', 'vs-canary-9b4d2e7f1a63');
