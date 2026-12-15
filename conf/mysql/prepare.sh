#!/usr/bin/env bash
set -euo pipefail
case "$(hostname -s)" in
    portal-db01) id=41; clients=(192.168.100.31 192.168.100.32 192.168.100.42) ;;
    portal-db02) id=42; clients=(192.168.100.31 192.168.100.32) ;;
    *) exit 1 ;;
esac
dir="$(cd "$(dirname "$0")" && pwd)"
sed -e "s/@SERVER_ID@/$id/" -e "s/@ADDRESS@/192.168.100.$id/" "$dir/server.cnf.in" > /etc/my.cnf.d/90-portal.cnf
if [[ ! -d /var/lib/mysql/mysql ]]; then
    printf '[mysqld]\nskip-networking\n' > /etc/my.cnf.d/99-portal-bootstrap.cnf
    restorecon -RF /etc/my.cnf.d /var/lib/mysql /var/log/mysql
    systemctl start mysqld
    mysql --protocol=SOCKET --socket=/var/lib/mysql/mysql.sock -uroot <<'SQL'
SET SQL_LOG_BIN=0;
ALTER USER 'root'@'localhost' IDENTIFIED WITH auth_socket;
SQL
    rm -f /etc/my.cnf.d/99-portal-bootstrap.cnf
fi
firewalld_zone="$(firewall-cmd --get-zone-of-interface=ens33)"
if [[ "$firewalld_zone" == 'no zone' || -z "$firewalld_zone" ]]; then
    firewalld_zone="$(firewall-cmd --get-default-zone)"
fi
for from in "${clients[@]}"; do
    firewall-cmd --permanent --zone="$firewalld_zone" --add-rich-rule="rule family='ipv4' source address='$from/32' port port='3306' protocol='tcp' accept"
done
firewall-cmd --reload
systemctl enable mysqld
systemctl restart mysqld
mysql --protocol=SOCKET --socket=/var/lib/mysql/mysql.sock -uroot -e "SELECT VERSION(), @@server_id, @@gtid_mode, @@log_bin;"
getenforce
