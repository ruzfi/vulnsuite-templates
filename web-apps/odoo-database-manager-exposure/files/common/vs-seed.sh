#!/bin/sh
set -eu

DB=vsdb
CONN="--db_host db --db_port 5432 --db_user odoo --db_password vs-db-odoo"
export PGPASSWORD=vs-db-odoo

i=0
until pg_isready -q -h db -p 5432 -U odoo; do
  i=$((i + 1))
  [ "$i" -lt 60 ] || { echo "seed: postgres not ready" >&2; exit 1; }
  sleep 1
done

if psql -h db -U odoo -d postgres -Atc "SELECT 1 FROM pg_database WHERE datname='$DB'" | grep -q 1; then
  echo "seed: database $DB already present"
  exit 0
fi

odoo -c /etc/odoo/odoo.conf $CONN -d "$DB" -i base --without-demo=all \
  --stop-after-init --no-http --log-level=warn

odoo shell -c /etc/odoo/odoo.conf $CONN -d "$DB" --no-http --log-level=warn <<'PY'
admin = env.ref('base.user_admin')
admin.password = 'Vs-4wN8cT2yKd6Rb9Mf3Qs7'
env['ir.attachment'].create({
    'name': 'vs-seed-note.txt',
    'raw': b'vulnsuite seeded attachment 5f2c81d9\n',
    'mimetype': 'text/plain',
})
env.cr.commit()
PY

echo "seed: database $DB initialised"
