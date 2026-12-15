#!/usr/bin/env bash
set -euo pipefail
url=https://www.portal.edu.cn
hostname
date -Is
case "${1:-}" in
  basic)
    curl -fsSI --noproxy '*' "http://www.portal.edu.cn/assets/style.css?test=1" |
        tee /dev/stderr | grep -qi '^Location: https://www.portal.edu.cn/assets/style.css?test=1'
    curl -fsSI --noproxy '*' --cacert "$HOME/site.crt" "$url/" |
        tee /dev/stderr | grep -qi '^X-Portal-DB: replica'
    openssl s_client -connect www.portal.edu.cn:443 -servername www.portal.edu.cn </dev/null 2>/dev/null |
        openssl x509 -noout -subject -ext subjectAltName
    headers="$(curl -fsSI --noproxy '*' --cacert "$HOME/site.crt" "$url/assets/style.css")"
    printf '%s\n' "$headers"
    grep -qiE '^Cache-Control:.*max-age=' <<<"$headers"
    if grep -qi '^X-Portal-Node:' <<<"$headers"; then exit 1; fi
    ;;
  distribution|only-web01)
    tmp="$(mktemp)"
    trap 'rm -f "$tmp"' EXIT
    for i in $(seq 1 20); do
      headers="$(curl -fsS --noproxy '*' --cacert "$HOME/site.crt" --max-time 4 -D - -o /dev/null "$url/")"
      node="$(awk 'tolower($1)=="x-portal-node:"{gsub(/\r/,"",$2); print $2}' <<<"$headers")"
      case "$node" in portal-web01.lab.local|portal-web02.lab.local) ;; *) exit 1 ;; esac
      printf '%02d %s %s\n' "$i" "$(date -Is)" "$node" | tee -a "$tmp"
    done
    awk '{print $3}' "$tmp" | sort | uniq -c
    first="$(grep -c portal-web01 "$tmp" || true)"
    second="$(grep -c portal-web02 "$tmp" || true)"
    if [[ "$1" == distribution ]]; then
       (( first >= 8 && first <= 12 && second >= 8 && second <= 12 ))
    else
       (( first == 20 && second == 0 ))
    fi
    ;;
  probe)
    for i in $(seq 1 "${2:-24}"); do
      now="$(date +%s%3N)"
      data="$(curl -sS --noproxy '*' --cacert "$HOME/site.crt" --connect-timeout 0.6 --max-time 1.2 -D - -o /dev/null -w 'status=%{http_code}' "$url/" 2>/dev/null || true)"
      code="$(sed -nE 's/^status=([0-9]{3}).*$/\1/p' <<<"$data")"
      edge="$(awk 'tolower($1)=="x-portal-edge:"{gsub(/\r/,"",$2); print $2}' <<<"$data")"
      db="$(awk 'tolower($1)=="x-portal-db:"{gsub(/\r/,"",$2); print $2}' <<<"$data")"
      printf '%s %s %s %s\n' "$now" "${code:-000}" "${edge:--}" "${db:--}"
      sleep 0.4
    done
    ;;
  benchmark)
    ab -l -n 2000 -c 200 -s 10 "$url/"
    ;;
  *) echo 'Unknown check mode' >&2; exit 2 ;;
esac
