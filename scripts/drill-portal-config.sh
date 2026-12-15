#!/usr/bin/env bash
set -euo pipefail
[[ "$(hostname -s)" == portal-lb01 ]]
ip -4 -br address show ens33 | grep -q '192.168.100.100/24'
base=/etc/nginx/nginx.conf
saved="$(mktemp /etc/nginx/.portal-config-drill.XXXXXX)"
cp -p "$base" "$saved"
rollback() {
    cp -p "$saved" "$base"
    restorecon "$base"
    nginx -t
    systemctl reload nginx
    rm -f "$saved"
}
trap rollback EXIT
hostname
date -Is
before="$(date +%s%3N)"
sed 's/192\.168\.100\.32:8080/192.168.100.32:8081/' "$saved" > "$base"
nginx -t
systemctl reload nginx
sleep 2
count=0
for n in $(seq 1 10); do
    header="$(curl -fsSI --max-time 4 --resolve www.portal.edu.cn:443:192.168.100.100 --cacert /home/ops/portal-lab-ca.crt https://www.portal.edu.cn/)"
    grep -qi '^X-Portal-Node: portal-web01' <<<"$header"
    count=$((count+1))
done
printf 'Successful dynamic requests through healthy web01: %s\n' "$count"
nginx -T 2>/dev/null | grep -F '192.168.100.32:8081'
grep -F '192.168.100.32:8081' /var/log/nginx/error.log | tail -3
rollback
trap - EXIT
finish="$(date +%s%3N)"
printf 'Configuration restored. Total injected interval including verification: %s ms\n' "$((finish-before))"
nginx -T 2>/dev/null | grep -F '192.168.100.32:8080'
date -Is
