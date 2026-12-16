#!/usr/bin/env bash
set -euo pipefail

bundle="${1:?configuration directory required}"
node="$(hostname -s)"
zone="$(firewall-cmd --get-zone-of-interface=ens33)"
if [[ "$zone" == 'no zone' || -z "$zone" ]]; then zone="$(firewall-cmd --get-default-zone)"; fi
install -d -m 0755 /srv/portal/public/assets
install -m 0644 "$bundle/site/style.css" /srv/portal/public/assets/style.css
install -d -m 0755 /srv/portal/public/assets/ui
install -m 0644 "$bundle/site/ui/style.css" "$bundle/site/ui/portal.js" /srv/portal/public/assets/ui/
install -d -m 0755 /srv/portal/public/portal-errors
install -m 0644 "$bundle/site/errors/"*.html /srv/portal/public/portal-errors/
semanage fcontext -a -t httpd_sys_content_t '/srv/portal(/.*)?' 2>/dev/null ||
    semanage fcontext -m -t httpd_sys_content_t '/srv/portal(/.*)?'

case "$node" in
    portal-web01|portal-web02)
        install -m 0644 "$bundle/site/index.php" /srv/portal/public/index.php
        install -m 0644 "$bundle/nginx/web.conf" /etc/nginx/nginx.conf
        install -m 0644 "$bundle/nginx/portal-fpm.conf" /etc/php-fpm.d/portal.conf
        if [[ -f /etc/php-fpm.d/www.conf && ! -f /etc/php-fpm.d/www.conf.portal-original ]]; then
            mv /etc/php-fpm.d/www.conf /etc/php-fpm.d/www.conf.portal-original
        fi
        install -d -m 0750 -o root -g nginx /etc/portal
        semanage fcontext -a -t httpd_sys_content_t '/etc/portal(/.*)?' 2>/dev/null ||
            semanage fcontext -m -t httpd_sys_content_t '/etc/portal(/.*)?'
        semanage port -m -t http_port_t -p tcp 8080
        restorecon -RF /etc/portal /etc/php-fpm.d
        setsebool -P httpd_can_network_connect_db on
        for from in 192.168.100.11 192.168.100.21 192.168.100.22; do
            firewall-cmd --permanent --zone="$zone" --add-rich-rule="rule family='ipv4' source address='$from/32' port port='8080' protocol='tcp' accept"
        done
        php-fpm -t
        systemctl enable php-fpm
        systemctl restart php-fpm
        ;;
    portal-lb01|portal-lb02)
        if [[ "$node" == portal-lb01 ]]; then
            local_ip=192.168.100.21 peer=192.168.100.22 priority=120
        else
            local_ip=192.168.100.22 peer=192.168.100.21 priority=90
        fi
        install -m 0644 "$bundle/nginx/edge.conf" /etc/nginx/nginx.conf
        install -d -m 0750 /etc/nginx/portal-tls
        install -m 0644 "$bundle/tls/site.crt" /etc/nginx/portal-tls/site.crt
        install -m 0600 "$bundle/tls/site.key" /etc/nginx/portal-tls/site.key
        rm -f "$bundle/tls/site.key"
        setsebool -P httpd_can_network_relay on
        for port in 80 443; do
            firewall-cmd --permanent --zone="$zone" --add-rich-rule="rule family='ipv4' source address='192.168.100.0/24' port port='$port' protocol='tcp' accept"
        done
        firewall-cmd --permanent --zone="$zone" --add-rich-rule="rule family='ipv4' source address='$peer/32' protocol value='vrrp' accept"
        alt_priority=$((210 - priority))
        sed -e "s/@ROUTER@/$node/" -e "s/@LOCAL@/$local_ip/" -e "s/@PEER@/$peer/" -e "s/@PRIORITY@/$priority/" -e "s/@ALT_PRIORITY@/$alt_priority/" "$bundle/keepalived/keepalived.conf.in" > /etc/keepalived/keepalived.conf
        restorecon -RF /etc/keepalived
        keepalived --config-test
        ;;
    *) echo "Unexpected portal node: $node" >&2; exit 1 ;;
esac

restorecon -RF /srv/portal /etc/nginx
firewall-cmd --reload
nginx -t
systemctl enable nginx
systemctl restart nginx
if [[ "$node" == portal-lb* ]]; then
    systemctl enable keepalived
    systemctl restart keepalived
    systemctl is-active keepalived
fi
systemctl is-active nginx
getenforce
