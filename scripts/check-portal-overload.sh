#!/usr/bin/env bash
set -euo pipefail
hostname
date -Is
normal="$(curl --cacert "$HOME/site.crt" -sS -o /dev/null -w '%{http_code}' https://www.portal.edu.cn/)"
blocked="$(curl --cacert "$HOME/site.crt" -sS -A PortalBadBot -o /dev/null -w '%{http_code}' https://www.portal.edu.cn/)"
printf 'normal=%s denied_ua=%s\n' "$normal" "$blocked"
test "$normal" = 200
test "$blocked" = 403
tmp="$(mktemp)"
trap 'rm -f "$tmp"' EXIT
ab -l -n 70 -c 25 "https://www.portal.edu.cn/feedback" > "$tmp"
cat "$tmp"
non2="$(awk '/Non-2xx responses:/{print $3}' "$tmp")"
test "${non2:-0}" -gt 0
for i in $(seq 1 20); do
    curl --cacert "$HOME/site.crt" -sS -o /dev/null -w '%{http_code}\n' https://www.portal.edu.cn/feedback
done | sort | uniq -c
test "$(curl --cacert "$HOME/site.crt" -sS -o /dev/null -w '%{http_code}' https://www.portal.edu.cn/)" = 200
