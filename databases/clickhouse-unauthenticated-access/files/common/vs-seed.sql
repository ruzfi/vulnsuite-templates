CREATE DATABASE IF NOT EXISTS vsdemo;
CREATE TABLE IF NOT EXISTS vsdemo.canary (id UInt32, token String, note String) ENGINE = MergeTree ORDER BY id;
TRUNCATE TABLE vsdemo.canary;
INSERT INTO vsdemo.canary VALUES (1, 'vs-canary-5d0b7e2a91c4', 'seeded at first start');
SET engine_file_truncate_on_insert = 1;
INSERT INTO FUNCTION file('vs-note.txt', 'LineAsString', 'line String') VALUES ('vs-file-note-a3f17c60');
