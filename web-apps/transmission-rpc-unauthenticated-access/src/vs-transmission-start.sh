#!/bin/sh
set -eu

HOME_DIR=/var/lib/vs-transmission
CONFIG_DIR="$HOME_DIR/config"
PASSWORD_FILE="$HOME_DIR/rpc-password"

umask 077
mkdir -p "$CONFIG_DIR"
rm -f "$PASSWORD_FILE"

if [ "${TRANSMISSION_RPC_AUTH:-off}" = "required" ]; then
    auth=true
    password=$(od -An -N24 -tx1 /dev/urandom | tr -d ' \n')
    printf '%s\n' "$password" > "$PASSWORD_FILE"
else
    auth=false
    password=""
fi

cat > "$CONFIG_DIR/settings.json" <<JSON
{
    "blocklist-enabled": false,
    "dht-enabled": false,
    "download-dir": "/srv/downloads",
    "incomplete-dir-enabled": false,
    "lpd-enabled": false,
    "pex-enabled": false,
    "port-forwarding-enabled": false,
    "rpc-authentication-required": $auth,
    "rpc-bind-address": "${TRANSMISSION_RPC_BIND:-127.0.0.1}",
    "rpc-enabled": true,
    "rpc-host-whitelist-enabled": false,
    "rpc-password": "$password",
    "rpc-port": 9091,
    "rpc-username": "admin",
    "rpc-whitelist-enabled": false,
    "script-torrent-done-enabled": false,
    "script-torrent-done-filename": "",
    "umask": "022",
    "utp-enabled": false
}
JSON

exec transmission-daemon --foreground --config-dir "$CONFIG_DIR" --log-level=info
