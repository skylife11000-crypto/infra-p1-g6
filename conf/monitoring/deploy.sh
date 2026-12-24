#!/usr/bin/env bash
set -euo pipefail
source="$(cd "$(dirname "$0")" && pwd)"
ip="$(ip -o -4 addr show dev ens33 | awk 'NR==1 {split($4,a,"/"); print a[1]}')"
zone="$(firewall-cmd --get-zone-of-interface=ens33)"
if [[ "$zone" == 'no zone' || -z "$zone" ]]; then zone="$(firewall-cmd --get-default-zone)"; fi
install -d -m 0755 /var/lib/portal-node-textfile
printf "ARGS='--web.listen-address=%s:9100 --collector.textfile.directory=/var/lib/portal-node-textfile --collector.systemd --collector.systemd.unit-include=(nginx|php-fpm|keepalived|mysqld|named|chronyd)\\\\.service'\n" "$ip" > /etc/sysconfig/node_exporter
restorecon /etc/sysconfig/node_exporter
firewall-cmd --permanent --zone="$zone" --add-rich-rule='rule family="ipv4" source address="192.168.100.11/32" port port="9100" protocol="tcp" accept'
if [[ "$ip" == 192.168.100.11 ]]; then
    install -d -m 0755 /usr/share/prometheus/consoles
    install -d -m 0755 -o prometheus -g prometheus /var/lib/prometheus/data
    install -m 0644 "$source/portal.html" /usr/share/prometheus/consoles/
    install -m 0644 "$source/prometheus.yml" /etc/prometheus/prometheus.yml
    install -m 0644 "$source/lab-ca.crt" /etc/prometheus/portal-lab-ca.crt
    printf "PROMETHEUS_OPTS='--config.file=/etc/prometheus/prometheus.yml --storage.tsdb.path=/var/lib/prometheus/data --web.listen-address=192.168.100.11:9090 --storage.tsdb.retention.time=7d'\n" > /etc/default/prometheus
    install -m 0755 "$source/probe.sh" /usr/local/sbin/portal-monitor-probe
    install -m 0644 "$source"/portal-monitor-probe.* /etc/systemd/system/
    restorecon -RF /etc/prometheus /usr/share/prometheus/consoles /var/lib/prometheus /etc/default/prometheus /usr/local/sbin/portal-monitor-probe
    promtool check config /etc/prometheus/prometheus.yml
    firewall-cmd --permanent --zone="$zone" --add-rich-rule='rule family="ipv4" source address="192.168.100.1/32" port port="9090" protocol="tcp" accept'
    firewall-cmd --permanent --zone="$zone" --add-rich-rule='rule family="ipv4" source address="192.168.100.21/32" port port="9090" protocol="tcp" accept'
    firewall-cmd --permanent --zone="$zone" --add-rich-rule='rule family="ipv4" source address="192.168.100.22/32" port port="9090" protocol="tcp" accept'
    systemctl daemon-reload
    systemctl enable --now portal-monitor-probe.timer
    systemctl start portal-monitor-probe.service
    systemctl enable prometheus
    systemctl restart prometheus
    systemctl is-active prometheus
fi
firewall-cmd --reload
systemctl enable node_exporter
systemctl restart node_exporter
systemctl is-active node_exporter
getenforce
