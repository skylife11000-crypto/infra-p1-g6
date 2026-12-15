#!/usr/bin/env bash
set -euo pipefail
[[ "$(hostname -s)" == portal-dns01 ]]
source="${1:?directory containing rpms and manifest.tsv}"
repo=/srv/portal-extra
dnf -y --disablerepo='*' --enablerepo=portal-local install createrepo_c
install -d -m 0755 "$repo"
while IFS=$'\t' read -r algo digest filename origin; do
    [[ "$algo" == sha256 && "$filename" == *.rpm && "$filename" != */* ]]
    printf '%s  %s\n' "$digest" "$source/rpms/$filename" | sha256sum --check --status
    rpmkeys --checksig "$source/rpms/$filename"
    install -m 0644 "$source/rpms/$filename" "$repo/$filename"
done < "$source/manifest.tsv"
createrepo_c --update "$repo"
restorecon -RF "$repo"
install -m 0644 "$(dirname "$0")/portal-offline-repo.service" /etc/systemd/system/
restorecon /etc/systemd/system/portal-offline-repo.service
systemctl daemon-reload
systemctl enable --now portal-offline-repo
zone="$(firewall-cmd --get-zone-of-interface="$(ip -o -4 addr show scope global | awk 'NR==1 {print $2}')")"
if [[ "$zone" == 'no zone' || -z "$zone" ]]; then zone="$(firewall-cmd --get-default-zone)"; fi
firewall-cmd --permanent --zone="$zone" --add-rich-rule='rule family="ipv4" source address="192.168.100.0/24" port port="8080" protocol="tcp" accept'
firewall-cmd --reload
systemctl is-active portal-offline-repo
curl -fsS --retry 3 http://192.168.100.11:8080/repodata/repomd.xml >/dev/null
