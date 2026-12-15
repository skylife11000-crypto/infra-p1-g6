#!/usr/bin/env bash
set -euo pipefail
staging="$(mktemp -d)"
trap 'rm -f "$staging/portal-extension.repo"; rmdir "$staging"' EXIT
cat > "$staging/portal-extension.repo" <<'REPO'
[portal-extension]
name=Campus portal signed offline RPM extension
baseurl=http://192.168.100.11:8080/
enabled=1
gpgcheck=1
gpgkey=file:///srv/openeuler/RPM-GPG-KEY-openEuler
REPO
dnf -q --setopt="reposdir=$staging" makecache --refresh
install -m 0644 "$staging/portal-extension.repo" /etc/yum.repos.d/portal-extension.repo
dnf -q repolist --enabled
