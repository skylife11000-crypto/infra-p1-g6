#!/usr/bin/env bash
set -euo pipefail
dir=/var/lib/portal-node-textfile
value=0
if curl -fsS --max-time 4 --cacert /etc/prometheus/portal-lab-ca.crt --resolve www.portal.edu.cn:443:192.168.100.100 https://www.portal.edu.cn/ >/dev/null; then
    value=1
fi
tmp="$(mktemp "$dir/.probe.XXXXXX")"
printf '# TYPE portal_https_up gauge\nportal_https_up %s\n# TYPE portal_https_probe_timestamp_seconds gauge\nportal_https_probe_timestamp_seconds %s\n' \
    "$value" "$(date +%s)" > "$tmp"
chmod 0644 "$tmp"
mv -f "$tmp" "$dir/portal_https.prom"
