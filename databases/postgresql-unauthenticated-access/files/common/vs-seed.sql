CREATE DATABASE vsdemo;
\connect vsdemo
CREATE TABLE canary (id integer PRIMARY KEY, token text NOT NULL, note text);
INSERT INTO canary VALUES (1, 'vs-canary-3e8a51d7c0b4', 'seeded at first start');
