#!/usr/bin/env bash
set -euo pipefail
umask 077
dir=/var/backups/portal
install -d -m 0700 "$dir"
target="$dir/portal-$(date +%Y%m%d-%H%M%S).sql"
partial="$(mktemp "$dir/.portal.XXXXXX")"
trap 'rm -f "$partial"' EXIT
mysqldump --protocol=SOCKET --socket=/var/lib/mysql/mysql.sock -uroot --single-transaction --set-gtid-purged=OFF --no-tablespaces portal > "$partial"
test -s "$partial"
mv "$partial" "$target"
printf '%s\n' "$target"
