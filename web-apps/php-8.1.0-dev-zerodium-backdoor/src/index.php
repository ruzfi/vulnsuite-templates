<?php
echo "vulnsuite php page\n";
echo "version=" . PHP_VERSION . "\n";
echo "sapi=" . PHP_SAPI . "\n";
echo "zlib=" . (extension_loaded('zlib') ? 'loaded' : 'missing') . "\n";
echo "zlib.output_compression=" . var_export(ini_get('zlib.output_compression'), true) . "\n";
