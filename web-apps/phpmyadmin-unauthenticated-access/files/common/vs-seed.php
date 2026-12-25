<?php
// Waits for the database sidecar, then creates vsdb.vs_marker with one row.
mysqli_report(MYSQLI_REPORT_OFF);
for ($i = 0; ; $i++) {
    $db = @mysqli_connect('db', 'root', 'vs-9Kq4TzR2mWc7XhB5', 'vsdb');
    if ($db) {
        break;
    }
    if ($i >= 90) {
        echo "seed: database not reachable\n";
        exit(2);
    }
    sleep(2);
}
$ok = mysqli_query($db, 'CREATE TABLE IF NOT EXISTS vs_marker (id INT PRIMARY KEY, source VARCHAR(16) NOT NULL, token VARCHAR(64) NOT NULL)')
    && mysqli_query($db, "REPLACE INTO vs_marker VALUES (1, 'seed', 'vs-canary-7c2e91b4a6d0')");
echo $ok ? "seed: ok\n" : 'seed: failed ' . mysqli_error($db) . "\n";
exit($ok ? 0 : 2);
