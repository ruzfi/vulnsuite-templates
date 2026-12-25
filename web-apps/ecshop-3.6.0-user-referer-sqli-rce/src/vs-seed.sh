#!/bin/sh
# Install ECShop into the db sidecar by posting the steps of its own web
# installer (install/index.php), in the order the installer page sends them.
set -eu
root=/var/www/html
[ -f "$root/data/install.lock" ] && { echo "already installed"; exit 0; }

i=0
until php -r 'mysqli_report(MYSQLI_REPORT_OFF); exit(@mysqli_connect("db", "ecshop", getenv("VS_DB_PASSWORD"), "ecshop") ? 0 : 1);' 2>/dev/null; do
  i=$((i + 1))
  [ "$i" -lt 90 ] || { echo "database not reachable" >&2; exit 1; }
  sleep 2
done

step() {
  name=$1; shift
  res=$(curl -sS -m 280 "http://127.0.0.1/install/index.php?lang=zh_cn&step=${name}" \
    --data-urlencode 'IS_AJAX_REQUEST=yes' "$@")
  [ "$res" = OK ] || { echo "installer step ${name}: ${res}" | head -c 2000 >&2; exit 1; }
}

step create_config_file \
  --data-urlencode 'db_host=db' \
  --data-urlencode 'db_port=3306' \
  --data-urlencode 'db_user=ecshop' \
  --data-urlencode "db_pass=${VS_DB_PASSWORD}" \
  --data-urlencode 'db_name=ecshop' \
  --data-urlencode 'db_prefix=ecs_' \
  --data-urlencode 'timezone=UTC'
step create_database \
  --data-urlencode 'db_host=db' \
  --data-urlencode 'db_port=3306' \
  --data-urlencode 'db_user=ecshop' \
  --data-urlencode "db_pass=${VS_DB_PASSWORD}" \
  --data-urlencode 'db_name=ecshop'
step install_base_data \
  --data-urlencode 'system_lang=zh_cn'
step create_admin_passport \
  --data-urlencode 'admin_name=admin' \
  --data-urlencode "admin_password=${VS_ADMIN_PASSWORD}" \
  --data-urlencode "admin_password2=${VS_ADMIN_PASSWORD}" \
  --data-urlencode 'admin_email=admin@vulnsuite.invalid'
step do_others \
  --data-urlencode 'system_lang=zh_cn' \
  --data-urlencode 'disable_captcha=1' \
  --data-urlencode 'install_demo=1' \
  --data-urlencode 'userinterface=ecshop'

curl -sS -m 280 -o /dev/null 'http://127.0.0.1/install/index.php?lang=zh_cn&step=done'
[ -f "$root/data/install.lock" ] || { echo "installer did not write data/install.lock" >&2; exit 1; }
echo "installed"
