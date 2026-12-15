#!/usr/bin/env bash
set -euo pipefail
umask 077
dir=/var/backups/portal
install -d -m 0700 "$dir"
exec 9>/run/lock/portal-backup.lock
flock -w 5 9
target="$dir/portal-$(date +%Y%m%d-%H%M%S).sql"
if [[ -e "$target" || -e "$target.sha256" ]]; then
    echo "Backup name already exists: $target" >&2
    exit 1
fi
partial="$(mktemp "$dir/.portal.XXXXXX")"
checksum_partial="$partial.sha256"
trap 'rm -f -- "$partial" "$checksum_partial"' EXIT
mysqldump --protocol=SOCKET --socket=/var/lib/mysql/mysql.sock -uroot --single-transaction --set-gtid-purged=OFF --no-tablespaces portal > "$partial"
test -s "$partial"
read -r checksum _ < <(sha256sum "$partial")
printf '%s  %s\n' "$checksum" "${target##*/}" > "$checksum_partial"
# Publish the checksum first so recovery never sees a new SQL file without it.
mv "$checksum_partial" "$target.sha256"
mv "$partial" "$target"
printf '%s\n' "$target"
