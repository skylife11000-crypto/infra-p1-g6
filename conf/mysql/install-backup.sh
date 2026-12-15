#!/usr/bin/env bash
set -euo pipefail

[[ "$(hostname -s)" == portal-db01 ]] || { echo 'Run on portal-db01 only' >&2; exit 1; }
[[ "$(id -u)" == 0 ]] || { echo 'Run with sudo' >&2; exit 1; }
source_dir="$(cd -- "$(dirname -- "$0")" && pwd)"
for script in backup.sh verify-backup.sh; do
    bash -n "$source_dir/$script"
done
command -v flock >/dev/null
command -v mysqldump >/dev/null
command -v sha256sum >/dev/null
systemctl is-active --quiet mysqld
if systemctl is-active --quiet portal-backup.service; then
    echo 'A portal backup is currently running; retry after it finishes.' >&2
    exit 1
fi

install -m 0750 "$source_dir/backup.sh" /usr/local/sbin/portal-backup
install -m 0750 "$source_dir/verify-backup.sh" /usr/local/sbin/portal-backup-verify
install -m 0644 "$source_dir/portal-backup.service" "$source_dir/portal-backup.timer" /etc/systemd/system/
restorecon /usr/local/sbin/portal-backup /usr/local/sbin/portal-backup-verify /etc/systemd/system/portal-backup.service /etc/systemd/system/portal-backup.timer
systemctl daemon-reload
systemctl enable --now portal-backup.timer
systemctl list-timers portal-backup.timer --all
