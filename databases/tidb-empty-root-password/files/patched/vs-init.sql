CREATE DATABASE vsdemo;
USE vsdemo;
CREATE TABLE canary (id INT PRIMARY KEY, token VARCHAR(64) NOT NULL, note VARCHAR(64));
INSERT INTO canary VALUES (1, 'vs-canary-5d2e9b71c0a4', 'seeded at first start');
ALTER USER 'root'@'%' IDENTIFIED BY 'vs-7Hq3TmZ9bXe4NwK6';
