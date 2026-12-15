#!/usr/bin/env bash
# Local DVD baseline for the seven VMware lab guests.
set -euo pipefail

role="$(hostname -s)"
case "$role" in
  portal-dns01|portal-lb01|portal-lb02|portal-web01|portal-web02|portal-db01|portal-db02) ;;
  *) echo "Unexpected host: $role" >&2; exit 1 ;;
esac

for tool in dnf nmcli chronyd chronyc firewall-cmd sshd; do
  command -v "$tool" >/dev/null
done
sshd -t
sshd -T | grep -Fx 'permitrootlogin no'
getent passwd ops >/dev/null

if ! grep -Fxq '# BEGIN infra-p1' /etc/hosts; then
  cat >> /etc/hosts <<'HOSTS'
# BEGIN infra-p1
192.168.100.11 portal-dns01.lab.local portal-dns01
192.168.100.21 portal-lb01.lab.local portal-lb01
192.168.100.22 portal-lb02.lab.local portal-lb02
192.168.100.31 portal-web01.lab.local portal-web01
192.168.100.32 portal-web02.lab.local portal-web02
192.168.100.41 portal-db01.lab.local portal-db01
192.168.100.42 portal-db02.lab.local portal-db02
# END infra-p1
HOSTS
fi

archive=/root/portal-base-original
install -d -m 0700 "$archive"
if [[ ! -f "$archive/chrony.conf" ]]; then
  cp -a /etc/chrony.conf "$archive/chrony.conf"
fi

media=/srv/openeuler
install -d -m 0755 "$media"
if ! mountpoint -q "$media"; then
  mount -o ro LABEL=openEuler-24.03-LTS-SP4-x86_64 "$media"
fi
test -s "$media/repodata/repomd.xml"
test -s "$media/RPM-GPG-KEY-openEuler"

fstab_entry='LABEL=openEuler-24.03-LTS-SP4-x86_64 /srv/openeuler iso9660 ro,nofail 0 0'
grep -Fxq "$fstab_entry" /etc/fstab || printf '%s\n' "$fstab_entry" >> /etc/fstab

tmp="$(mktemp -d)"
trap 'rm -f "$tmp/portal-local.repo"; rmdir "$tmp"' EXIT
cat > "$tmp/portal-local.repo" <<'EOF'
[portal-local]
name=openEuler 24.03 LTS SP4 local DVD
baseurl=file:///srv/openeuler
enabled=1
gpgcheck=1
gpgkey=file:///srv/openeuler/RPM-GPG-KEY-openEuler
EOF
dnf --setopt="reposdir=$tmp" --setopt=timeout=10 makecache --refresh
backup="$(mktemp -d "$archive/repos.XXXXXXXX")"
for repo in /etc/yum.repos.d/*.repo; do
  [[ -f "$repo" ]] || continue
  cp -a "$repo" "$backup/"
done
install -m 0644 "$tmp/portal-local.repo" /etc/yum.repos.d/portal-local.repo
for repo in /etc/yum.repos.d/*.repo; do
  if [[ -f "$repo" && "$repo" != /etc/yum.repos.d/portal-local.repo ]]; then
    mv "$repo" "$backup/"
  fi
done

if [[ "$role" == portal-dns01 ]]; then
  timing=('local stratum 10' 'allow 192.168.100.0/24')
  zone="$(firewall-cmd --get-zone-of-interface="$(ip -o -4 addr show scope global | awk 'NR==1 {print $2}')")"
  if [[ "$zone" == 'no zone' || -z "$zone" ]]; then
    zone="$(firewall-cmd --get-default-zone)"
  fi
  firewall-cmd --permanent --zone="$zone" --add-rich-rule='rule family="ipv4" source address="192.168.100.0/24" service name="ntp" accept'
  firewall-cmd --reload
else
  timing=('server 192.168.100.11 iburst')
fi
printf '%s\n' "${timing[@]}" 'driftfile /var/lib/chrony/drift' 'makestep 1.0 3' 'rtcsync' > /etc/chrony.conf
systemctl enable chronyd
systemctl restart chronyd
chronyc tracking
