#!/bin/sh
# Talks to the local snmpd with the stock net-snmp client tools.
#
#   vs-snmp-probe       anonymous checks: read sysContact.0 with the community
#                       "public" (SNMPv1 and v2c over UDP, v2c over TCP), then
#                       write a marker to sysName.0 with the community
#                       "private", read it back and restore the old value.
#   vs-snmp-probe v3    control: the same read and write as the SNMPv3 authPriv
#                       user named in VS_SNMP_USER, plus how many community
#                       requests snmpd itself counted as rejected while one
#                       "public" request was sent.
set -u
UDP=udp:127.0.0.1:161
TCP=tcp:127.0.0.1:161
OPT="-t 2 -r 1 -Oqv"
SYSCONTACT=.1.3.6.1.2.1.1.4.0
SYSNAME=.1.3.6.1.2.1.1.5.0
BADCOMMUNITY=.1.3.6.1.2.1.11.4.0
MARKER="vs-marker-$$"

fail() {
  case "$1" in
    *Timeout*) echo "no response" ;;
    *) echo "error ($(printf '%s' "$1" | head -n 1))" ;;
  esac
}

get() {
  if out=$(snmpget $OPT "$@" 2>&1); then printf '%s\n' "$out" | sed 's/^"\(.*\)"$/\1/'; else printf '%s\n' "$out"; return 1; fi
}

rd() {
  label=$1; shift
  if out=$(get "$@"); then echo "read $label: $out"; else echo "read $label: $(fail "$out")"; fi
}

wr() {
  label=$1; shift
  if ! old=$(get "$@" "$SYSNAME"); then echo "write $label: $(fail "$old")"; return; fi
  if ! out=$(snmpset $OPT "$@" "$SYSNAME" s "$MARKER" 2>&1); then echo "write $label: $(fail "$out")"; return; fi
  back=$(get "$@" "$SYSNAME")
  snmpset $OPT "$@" "$SYSNAME" s "$old" >/dev/null 2>&1
  now=$(get "$@" "$SYSNAME")
  if [ "$back" = "$MARKER" ] && [ "$now" = "$old" ]; then
    echo "write $label: ok (sysName.0 read back as the marker, then restored)"
  else
    echo "write $label: unexpected (read back '$back', now '$now')"
  fi
}

case "${1:-}" in
  "")
    rd "v1 public udp" -v1 -c public "$UDP" "$SYSCONTACT"
    rd "v2c public udp" -v2c -c public "$UDP" "$SYSCONTACT"
    rd "v2c public tcp" -v2c -c public "$TCP" "$SYSCONTACT"
    wr "v2c private udp" -v2c -c private "$UDP"
    ;;
  v3)
    : "${VS_SNMP_USER:?}" "${VS_SNMP_AUTH:?}" "${VS_SNMP_PRIV:?}"
    set -- -v3 -l authPriv -u "$VS_SNMP_USER" -a SHA-256 -A "$VS_SNMP_AUTH" -x AES -X "$VS_SNMP_PRIV" "$UDP"
    rd "v3 authPriv udp" "$@" "$SYSCONTACT"
    wr "v3 authPriv udp" "$@"
    before=$(snmpget $OPT "$@" "$BADCOMMUNITY" 2>/dev/null) || before=
    snmpget -t 1 -r 0 -v2c -c public "$UDP" "$SYSCONTACT" >/dev/null 2>&1
    after=$(snmpget $OPT "$@" "$BADCOMMUNITY" 2>/dev/null) || after=
    if [ -n "$before" ] && [ -n "$after" ]; then
      echo "snmpInBadCommunityNames: +$((after - before)) after one public request"
    else
      echo "snmpInBadCommunityNames: unreadable"
    fi
    ;;
  *) echo "usage: vs-snmp-probe [v3]" >&2; exit 2 ;;
esac
