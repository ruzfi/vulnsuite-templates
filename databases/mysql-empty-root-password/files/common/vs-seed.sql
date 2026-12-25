CREATE DATABASE vsdemo;
USE vsdemo;
CREATE TABLE canary (id INT PRIMARY KEY, token VARCHAR(64) NOT NULL, note VARCHAR(64));
INSERT INTO canary VALUES (1, 'vs-canary-8c41f6a2d95e', 'seeded at first start');
