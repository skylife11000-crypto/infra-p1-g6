#!/usr/bin/env bash
set -euo pipefail
incoming="${1:?directory containing site.crt and site.key}"
dir=/etc/nginx/portal-tls
umask 077
openssl x509 -in "$incoming/site.crt" -checkhost www.portal.edu.cn -noout
openssl x509 -in "$incoming/site.crt" -checkend 86400 -noout
cmp -s <(openssl x509 -in "$incoming/site.crt" -pubkey -noout) <(openssl pkey -in "$incoming/site.key" -pubout)
backup="$(mktemp -d "$dir/backup.XXXXXXXX")"
cp -p "$dir/site.crt" "$dir/site.key" "$backup/"
install -m 0644 "$incoming/site.crt" "$dir/site.crt.next"
install -m 0600 "$incoming/site.key" "$dir/site.key.next"
mv -f "$dir/site.crt.next" "$dir/site.crt"
mv -f "$dir/site.key.next" "$dir/site.key"
restorecon "$dir/site.crt" "$dir/site.key"
if ! nginx -t || ! systemctl reload nginx; then
    cp -p "$backup/site.crt" "$backup/site.key" "$dir/"
    restorecon "$dir/site.crt" "$dir/site.key"
    nginx -t && systemctl reload nginx
    exit 1
fi
openssl x509 -in "$dir/site.crt" -noout -serial -dates -issuer
rm -f "$incoming/site.key"
