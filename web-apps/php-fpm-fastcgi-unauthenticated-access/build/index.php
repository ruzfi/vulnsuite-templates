<?php
header('Content-Type: text/plain');
printf("vs-site-ok sapi=%s include=%s prepend=[%s]\n", php_sapi_name(), ini_get('allow_url_include') ?: '0', ini_get('auto_prepend_file'));
