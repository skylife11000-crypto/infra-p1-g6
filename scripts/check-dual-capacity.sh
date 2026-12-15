#!/usr/bin/env bash
set -euo pipefail
hostname
date -Is
t="$(mktemp -d)"
trap 'rm -f "$t/100" "$t/101"; rmdir "$t"' EXIT
start="$(date +%s%3N)"
ab -l -n 1000 -c 100 -s 10 https://192.168.100.100/ >"$t/100" 2>&1 & a=$!
ab -l -n 1000 -c 100 -s 10 https://192.168.100.101/ >"$t/101" 2>&1 & b=$!
wait "$a"
wait "$b"
end="$(date +%s%3N)"
for address in 100 101; do
    printf 'VIP %s\n' "$address"
    grep -E 'Complete requests:|Failed requests:|Non-2xx responses:|Requests per second:' "$t/$address"
    awk '/Failed requests:/{if ($3!=0) exit 1} /Non-2xx responses:/{if ($3!=0) exit 1}' "$t/$address"
    grep -Eq 'Complete requests:[[:space:]]+1000$' "$t/$address"
done
printf 'batch_elapsed_ms=%s\n' "$((end-start))"
