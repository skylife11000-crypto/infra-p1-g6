#!/usr/bin/env bash
set -euo pipefail
[[ "$(hostname -s)" == portal-db01 ]]
host="$(hostname)"
printf '%s %s\n' "$host" "$(date -Is)"
mysql_cmd=(mysql --protocol=SOCKET --socket=/var/lib/mysql/mysql.sock -uroot)
mysql_local() {
    { printf 'SET SQL_LOG_BIN=0;\n'; cat; } | "${mysql_cmd[@]}" "$@"
}
snapshot="$(find /var/backups/portal -maxdepth 1 -type f -name 'portal-*.sql' -print | sort | tail -n 1)"
test -s "$snapshot"
printf 'Backup file: %s\n' "$snapshot"
if [[ -r "$snapshot.sha256" ]]; then
    (cd -- "$(dirname -- "$snapshot")" && sha256sum --check -- "$(basename -- "$snapshot.sha256")")
else
    printf 'Historical backup without a stored checksum. Current SHA-256 follows.\n'
    sha256sum "$snapshot"
fi
scratch="portal_recovery_$(date +%Y%m%d%H%M%S)"
printf 'CREATE DATABASE `%s`;\n' "$scratch" | mysql_local
cleanup() { printf 'DROP DATABASE IF EXISTS `%s`;\n' "$scratch" | mysql_local; }
trap cleanup EXIT
mysql_local "$scratch" < "$snapshot"
before="$("${mysql_cmd[@]}" -N "$scratch" -e 'SELECT COUNT(*) FROM notices;')"
printf 'DROP TABLE notices;\n' | mysql_local "$scratch"
printf 'Scratch table count after drop: '
"${mysql_cmd[@]}" -N "$scratch" -e "SELECT COUNT(*) FROM information_schema.tables WHERE table_schema=DATABASE() AND table_name='notices';"
start="$(date +%s%3N)"
mysql_local "$scratch" < "$snapshot"
finish="$(date +%s%3N)"
after="$("${mysql_cmd[@]}" -N "$scratch" -e 'SELECT COUNT(*) FROM notices;')"
printf 'Scratch database %s: before=%s restored=%s elapsed_ms=%s\n' "$scratch" "$before" "$after" "$((finish-start))"
test "$before" -eq "$after"
test "$after" -gt 0
"${mysql_cmd[@]}" -N -e 'SELECT COUNT(*) AS production_notices FROM portal.notices;'
