<?php
$dsn = sprintf('mysql:host=%s;dbname=%s', getenv('DB_HOST') ?: 'localhost', getenv('DB_NAME') ?: 'app');
$configured = getenv('DB_PASSWORD') !== false && getenv('PAYMENT_API_KEY') !== false;
?>
<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<title>Harbor Books</title>
</head>
<body>
<h1>Harbor Books</h1>
<p>Second-hand books, shipped from the quay every weekday.</p>
<ul>
<li>Catalogue: <?= htmlspecialchars($dsn) ?></li>
<li>Checkout: <?= $configured ? 'configured' : 'not configured' ?></li>
</ul>
</body>
</html>
