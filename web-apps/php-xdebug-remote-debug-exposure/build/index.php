<?php
$items = ['keyboard' => 3, 'monitor' => 1, 'dock' => 2];
$total = array_sum($items);
?>
<!doctype html>
<html>
<head><title>Stock room</title></head>
<body>
<h1>Stock room</h1>
<ul>
<?php foreach ($items as $name => $count): ?>
<li><?= htmlspecialchars($name) ?>: <?= $count ?></li>
<?php endforeach; ?>
</ul>
<p>stock-total=<?= $total ?></p>
</body>
</html>
