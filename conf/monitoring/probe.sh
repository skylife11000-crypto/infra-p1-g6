#!/usr/bin/env bash
set -euo pipefail
dir=/var/lib/portal-node-textfile
ca=/etc/prometheus/portal-lab-ca.crt
now="$(date +%s)"

# 1. Primary VIP (.100) HTTPS probe + latency + edge + DB read route
https_up=0
https_ms=0
vip100_lb01=0
vip100_lb02=0
db_replica=0
db_primary=0
db_unknown=0

hdr100="$(mktemp)"
trap 'rm -f "$hdr100"' EXIT
meta="$(curl -sS --connect-timeout 1 --max-time 3 --cacert "$ca" \
  --resolve www.portal.edu.cn:443:192.168.100.100 \
  -D "$hdr100" -o /dev/null -w '%{http_code} %{time_total}' \
  https://www.portal.edu.cn/ 2>/dev/null || echo '000 0')"
code100="${meta%% *}"
time100="${meta##* }"
https_ms="$(awk -v t="$time100" 'BEGIN{printf "%.1f", t*1000}')"

edge100="$(awk 'BEGIN{IGNORECASE=1}/^x-portal-edge:/{gsub(/\r/,"",$2);print $2;exit}' "$hdr100" 2>/dev/null || true)"
db100="$(awk 'BEGIN{IGNORECASE=1}/^x-portal-db:/{gsub(/\r/,"",$2);print $2;exit}' "$hdr100" 2>/dev/null || true)"

if [[ "$code100" == "200" ]]; then
  https_up=1
fi
case "$edge100" in
  portal-lb01*) vip100_lb01=1 ;;
  portal-lb02*) vip100_lb02=1 ;;
esac
case "$db100" in
  replica) db_replica=1 ;;
  primary) db_primary=1 ;;
  *) db_unknown=1 ;;
esac

# 2. Secondary VIP (.101) edge owner
vip101_lb01=0
vip101_lb02=0
edge101="$(curl -sSI --connect-timeout 1 --max-time 2 --cacert "$ca" \
  --resolve dual.portal.edu.cn:443:192.168.100.101 \
  https://dual.portal.edu.cn/ 2>/dev/null | awk 'BEGIN{IGNORECASE=1}/^x-portal-edge:/{gsub(/\r/,"",$2);print $2;exit}' || true)"
case "$edge101" in
  portal-lb01*) vip101_lb01=1 ;;
  portal-lb02*) vip101_lb02=1 ;;
esac

# 3. Direct LB HTTPS health (lb01 .21 & lb02 .22)
lb01_up=0
lb02_up=0
if curl -fsSI --connect-timeout 1 --max-time 2 --cacert "$ca" --resolve www.portal.edu.cn:443:192.168.100.21 https://www.portal.edu.cn/ >/dev/null 2>&1; then lb01_up=1; fi
if curl -fsSI --connect-timeout 1 --max-time 2 --cacert "$ca" --resolve www.portal.edu.cn:443:192.168.100.22 https://www.portal.edu.cn/ >/dev/null 2>&1; then lb02_up=1; fi

# 4. Direct Web healthz (web01 .31 & web02 .32)
web01_up=0
web02_up=0
if curl -fsS --connect-timeout 1 --max-time 2 http://192.168.100.31:8080/healthz >/dev/null 2>&1; then web01_up=1; fi
if curl -fsS --connect-timeout 1 --max-time 2 http://192.168.100.32:8080/healthz >/dev/null 2>&1; then web02_up=1; fi

# 5. Live 6-request Web round-robin traffic share
w1_hits=0
w2_hits=0
w_ok=0
for _ in 1 2 3 4 5 6; do
  n="$(curl -fsSI --connect-timeout 1 --max-time 2 --cacert "$ca" \
    --resolve www.portal.edu.cn:443:192.168.100.100 \
    https://www.portal.edu.cn/ 2>/dev/null | awk 'BEGIN{IGNORECASE=1}/^x-portal-node:/{gsub(/\r/,"",$2);print $2;exit}' || true)"
  case "$n" in
    portal-web01*) w1_hits=$((w1_hits + 1)); w_ok=$((w_ok + 1)) ;;
    portal-web02*) w2_hits=$((w2_hits + 1)); w_ok=$((w_ok + 1)) ;;
  esac
done
if (( w_ok > 0 )); then
  w1_pct="$(awk -v a="$w1_hits" -v t="$w_ok" 'BEGIN{printf "%.1f", (a*100.0)/t}')"
  w2_pct="$(awk -v a="$w2_hits" -v t="$w_ok" 'BEGIN{printf "%.1f", (a*100.0)/t}')"
else
  w1_pct="0.0"
  w2_pct="0.0"
fi

# 6. Direct DNS primary (.11) & secondary (.42) health
dns01_up=0
dns02_up=0
if dig +time=1 +tries=1 +short www.portal.edu.cn @192.168.100.11 2>/dev/null | grep -qx '192.168.100.100'; then dns01_up=1; fi
if dig +time=1 +tries=1 +short www.portal.edu.cn @192.168.100.42 2>/dev/null | grep -qx '192.168.100.100'; then dns02_up=1; fi

# 7. DNS01 offline local NTP source verification (real chronyc tracking, never hardcoded)
dns01_local_src=0
dns01_stratum=0
dns01_leap_ok=0
if ch_out="$(chronyc tracking 2>/dev/null)"; then
  ch_ref="$(printf '%s\n' "$ch_out" | awk -F':' '/^Reference ID/{gsub(/^[ \t]+/,"",$2); print $2; exit}')"
  ch_str="$(printf '%s\n' "$ch_out" | awk -F':' '/^Stratum/{gsub(/[^0-9]/,"",$2); print $2; exit}')"
  ch_leap="$(printf '%s\n' "$ch_out" | awk -F':' '/^Leap status/{gsub(/^[ \t]+|[ \t]+$/,"",$2); print $2; exit}')"
  [[ -n "$ch_str" ]] && dns01_stratum="$ch_str"
  [[ "$ch_leap" == "Normal" ]] && dns01_leap_ok=1
  if [[ "$ch_ref" == 7F7F0101* && "$dns01_stratum" -gt 0 && "$dns01_leap_ok" -eq 1 ]]; then
    dns01_local_src=1
  fi
fi

tmp="$(mktemp "$dir/.probe.XXXXXX")"
cat > "$tmp" <<EOF
# TYPE portal_https_up gauge
portal_https_up $https_up
# TYPE portal_https_probe_timestamp_seconds gauge
portal_https_probe_timestamp_seconds $now
# TYPE portal_https_latency_ms gauge
portal_https_latency_ms $https_ms
# TYPE portal_vip_edge gauge
portal_vip_edge{vip="100",edge="lb01"} $vip100_lb01
portal_vip_edge{vip="100",edge="lb02"} $vip100_lb02
portal_vip_edge{vip="101",edge="lb01"} $vip101_lb01
portal_vip_edge{vip="101",edge="lb02"} $vip101_lb02
# TYPE portal_lb_https_up gauge
portal_lb_https_up{node="lb01"} $lb01_up
portal_lb_https_up{node="lb02"} $lb02_up
# TYPE portal_web_health gauge
portal_web_health{node="web01"} $web01_up
portal_web_health{node="web02"} $web02_up
# TYPE portal_web_share_pct gauge
portal_web_share_pct{node="web01"} $w1_pct
portal_web_share_pct{node="web02"} $w2_pct
# TYPE portal_web_probe_ok gauge
portal_web_probe_ok $w_ok
# TYPE portal_db_route gauge
portal_db_route{route="replica"} $db_replica
portal_db_route{route="primary"} $db_primary
portal_db_route{route="unknown"} $db_unknown
# TYPE portal_dns_up gauge
portal_dns_up{node="dns01"} $dns01_up
portal_dns_up{node="db02"} $dns02_up
# TYPE portal_dns01_chrony_local_source gauge
portal_dns01_chrony_local_source $dns01_local_src
# TYPE portal_dns01_chrony_stratum gauge
portal_dns01_chrony_stratum $dns01_stratum
# TYPE portal_dns01_chrony_leap_normal gauge
portal_dns01_chrony_leap_normal $dns01_leap_ok
EOF
chmod 0644 "$tmp"
mv -f "$tmp" "$dir/portal_https.prom"
