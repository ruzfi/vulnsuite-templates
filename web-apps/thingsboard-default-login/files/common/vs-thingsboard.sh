#!/bin/sh
# Usage: vs-thingsboard.sh seed [change-passwords] | probe [changed]
# seed waits until the REST API answers. With "change-passwords" it then
# changes the password of every account the installer created, each one
# logged in with its shipped password, through api/auth/changePassword.
# probe prints one line per check; "changed" also tries the new passwords.
B=http://127.0.0.1:9090/api
J='Content-Type: application/json'
SYS=sysadmin@thingsboard.org
TEN=tenant@thingsboard.org
CUS=customer@thingsboard.org
NEW_SYS=Vs-6hT2qN8wXb4Rk9Ld3Mz7
NEW_TEN=Vs-9cP5vJ3mYs7Qf2Wg8Kx4
NEW_CUS=Vs-4zR7bH2nDt6Lw9Ma3Vp8
O=$(mktemp)
H=$(mktemp)
trap 'rm -f "$O" "$H"' EXIT

req() {
  m=$1
  u=$2
  shift 2
  : >"$O"
  wget -q -S -O "$O" --content-on-error --timeout=20 --tries=1 --method="$m" "$@" "$B$u" 2>"$H"
  awk '$1 ~ /^HTTP\// { c = $2 } END { print c + 0 }' "$H"
}

field() {
  sed -n "s/.*\"$1\":\"\([^\"]*\)\".*/\1/p" "$O"
}

titles() {
  grep -o '"title":"[^"]*"' "$O" | sed 's/.*:"\(.*\)"/\1/' | sort | tr '\n' ' ' | sed 's/ $//'
}

login() {
  LC=$(req POST /auth/login --header "$J" --body-data "{\"username\":\"$1\",\"password\":\"$2\"}")
  TOKEN=$(field token)
  [ "$LC" = 200 ] || TOKEN=
}

who() {
  login "$2" "$3"
  if [ -n "$TOKEN" ]; then
    A="X-Authorization: Bearer $TOKEN"
    req GET /auth/user --header "$A" >/dev/null
    echo "$1: login=$LC authority=$(field authority) tenants=$(req GET '/tenants?pageSize=20&page=0' --header "$A")"
  else
    echo "$1: login=$LC"
  fi
}

sysadmin() {
  login "$SYS" "$2"
  if [ -z "$TOKEN" ]; then
    echo "$1 sysadmin: login=$LC"
    return 1
  fi
  A="X-Authorization: Bearer $TOKEN"
  req GET /auth/user --header "$A" >/dev/null
  a=$(field authority)
  req GET /system/info --header "$A" >/dev/null
  echo "$1 sysadmin: login=$LC authority=$a version=$(field version)"
  c=$(req GET '/tenants?pageSize=20&page=0' --header "$A")
  t=$(titles)
  echo "$1 sysadmin token: tenants=$c [$t] settings=$(req GET /admin/settings/general --header "$A") security=$(req GET /admin/securitySettings --header "$A")"
}

change() {
  login "$1" "$2"
  if [ -z "$TOKEN" ]; then
    login "$1" "$3"
    [ -n "$TOKEN" ] && return 0
    echo "cannot log in as $1" >&2
    exit 1
  fi
  c=$(req POST /auth/changePassword --header "$J" --header "X-Authorization: Bearer $TOKEN" \
    --body-data "{\"currentPassword\":\"$2\",\"newPassword\":\"$3\"}")
  if [ "$c" != 200 ]; then
    echo "could not change the password of $1: $c" >&2
    exit 1
  fi
}

case "$1" in
seed)
  i=0
  while :; do
    login "$SYS" vs-wrong
    [ "$LC" = 401 ] && break
    i=$((i + 1))
    if [ "$i" -ge 300 ]; then
      echo "thingsboard is not up" >&2
      exit 1
    fi
    sleep 2
  done
  if [ "$2" = "change-passwords" ]; then
    change "$SYS" sysadmin "$NEW_SYS"
    change "$TEN" tenant "$NEW_TEN"
    for u in customer customerA customerB customerC; do
      change "$u@thingsboard.org" customer "$NEW_CUS"
    done
  fi
  echo seeded
  ;;
probe)
  echo "no token: tenants=$(req GET '/tenants?pageSize=20&page=0') settings=$(req GET /admin/settings/general)"
  login "$SYS" vs-wrong
  echo "wrong password: login=$LC"
  if sysadmin default sysadmin; then
    c=$(req POST /tenant --header "$J" --header "$A" --body-data '{"title":"vs-probe"}')
    id=$(sed -n 's/^{"id":{"entityType":"TENANT","id":"\([0-9a-f-]*\)"}.*/\1/p' "$O")
    req GET '/tenants?pageSize=20&page=0' --header "$A" >/dev/null
    l=$(titles)
    d=$(req DELETE "/tenant/$id" --header "$A")
    req GET '/tenants?pageSize=20&page=0' --header "$A" >/dev/null
    echo "default sysadmin token: create vs-probe=$c listed=[$l] delete=$d after=[$(titles)]"
  fi
  who "default tenant" "$TEN" tenant
  who "default customer" "$CUS" customer
  if [ "$2" = "changed" ]; then
    sysadmin changed "$NEW_SYS"
    who "changed tenant" "$TEN" "$NEW_TEN"
    who "changed customer" "$CUS" "$NEW_CUS"
  else
    echo "changed password: not set"
  fi
  ;;
*)
  echo "usage: $0 seed [change-passwords] | probe [changed]" >&2
  exit 2
  ;;
esac
