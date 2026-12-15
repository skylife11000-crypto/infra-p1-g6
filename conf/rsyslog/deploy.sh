#!/usr/bin/env bash
set -euo pipefail
source="$(cd "$(dirname "$0")" && pwd)"
if [[ "$(hostname -s)" == portal-dns01 ]]; then
    install -d -m 0750 /var/log/portal-remote
    semanage fcontext -a -t var_log_t '/var/log/portal-remote(/.*)?' 2>/dev/null ||
        semanage fcontext -m -t var_log_t '/var/log/portal-remote(/.*)?'
    restorecon -RF /var/log/portal-remote
    zone="$(firewall-cmd --get-zone-of-interface=ens33)"
    if [[ "$zone" == 'no zone' || -z "$zone" ]]; then zone="$(firewall-cmd --get-default-zone)"; fi
    for address in 21 22 31 32 41 42; do
        firewall-cmd --permanent --zone="$zone"             --add-rich-rule="rule family='ipv4' source address='192.168.100.$address/32' port port='514' protocol='tcp' accept"
    done
    firewall-cmd --reload
    config=receiver
else
    config=sender
fi
install -m 0644 "$source/$config.conf" /etc/rsyslog.d/45-portal.conf
restorecon /etc/rsyslog.d/45-portal.conf
rsyslogd -N1
systemctl enable rsyslog
systemctl restart rsyslog
systemctl is-active rsyslog
