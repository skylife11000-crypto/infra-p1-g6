#!/usr/bin/env bash
set -euo pipefail
node="$(hostname -s)"
case "$node" in
  portal-dns01) role=primary ;;
  portal-db02) role=secondary ;;
  *) echo "Unexpected DNS node: $node" >&2; exit 1 ;;
esac
source="$(cd "$(dirname "$0")" && pwd)"
dnf -y install bind bind-utils
named-checkconf "$source/$role.conf"
if [ "$role" = primary ]; then
    for zone in portal.edu.cn.zone 100.168.192.rev; do
        install -m 0640 -o root -g named "$source/$zone" "/var/named/$zone"
        restorecon "/var/named/$zone"
    done
    named-checkzone portal.edu.cn /var/named/portal.edu.cn.zone
    named-checkzone 100.168.192.in-addr.arpa /var/named/100.168.192.rev
fi
if [ ! -f /etc/named.conf.portal-original ]; then
    cp -a /etc/named.conf /etc/named.conf.portal-original
fi
install -m 0640 -o root -g named "$source/$role.conf" /etc/named.conf
restorecon /etc/named.conf
named-checkconf -z
zone="$(firewall-cmd --get-zone-of-interface="$(ip -o -4 addr show scope global | awk 'NR==1 {print $2}')")"
if [[ "$zone" == 'no zone' || -z "$zone" ]]; then
    zone="$(firewall-cmd --get-default-zone)"
fi
firewall-cmd --permanent --zone="$zone" --add-rich-rule='rule family="ipv4" source address="192.168.100.0/24" service name="dns" accept'
firewall-cmd --reload
systemctl enable named
systemctl restart named
systemctl is-active named
