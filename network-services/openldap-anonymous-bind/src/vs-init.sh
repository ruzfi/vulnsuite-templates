#!/bin/sh
# Starts slapd in the foreground the way the package's init script does
# (it binds port 389 and then drops to the openldap user). The file
# descriptor limit is lowered first: slapd sizes its connection tables from
# it, and a container usually inherits a very large one.
ulimit -n 1024
exec /usr/sbin/slapd -h "ldap:/// ldapi:///" -u openldap -g openldap -F /etc/ldap/slapd.d -d 0
