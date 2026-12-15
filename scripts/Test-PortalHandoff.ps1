param(
    [string]$PackageDirectory = 'D:/study/portal-vms/packages/rpms',
    [string]$KeyPath = (Join-Path $env:USERPROFILE '.ssh/portal-oe-lab-ed25519'),
    [string]$KnownHosts = 'D:/study/portal-vms/install/known_hosts'
)

$ErrorActionPreference = 'Stop'
$repository = Split-Path -Parent $PSScriptRoot
$manifest = Join-Path $repository 'evidence/offline-repo/manifest.tsv'
$packageCount = 0
foreach ($line in Get-Content -LiteralPath $manifest) {
    if ([string]::IsNullOrWhiteSpace($line)) { continue }
    $algorithm, $expected, $name, $origin = $line -split "`t"
    if ($algorithm -ne 'sha256' -or $expected -notmatch '^[a-f0-9]{64}$' -or $name -notmatch '^[a-zA-Z0-9._+-]+\.rpm$') {
        throw 'Invalid RPM manifest row.'
    }
    $package = Join-Path $PackageDirectory $name
    if ((Get-FileHash -LiteralPath $package -Algorithm SHA256).Hash -ne $expected) {
        throw "RPM checksum failed: $name"
    }
    $packageCount++
}
if ($packageCount -eq 0) { throw 'No offline packages were verified.' }
"RPM manifest verified: $packageCount"

$sshOptions = @(
    '-i', $KeyPath, '-o', 'BatchMode=yes', '-o', 'ConnectTimeout=5',
    '-o', 'StrictHostKeyChecking=yes', '-o', "UserKnownHostsFile=$KnownHosts"
)
$dnsCheck = @'
set -e
hostname
date -Is
for address in 192.168.100.11 192.168.100.42; do
    result="$(dig +time=2 +tries=1 +short www.portal.edu.cn @"$address")"
    printf 'DNS %s www: %s\n' "$address" "$result"
    test "$result" = 192.168.100.100
done
headers="$(curl --max-time 8 --cacert /home/ops/site.crt -fsSI https://www.portal.edu.cn/)"
printf '%s\n' "$headers" | grep -Ei '^(HTTP/|X-Portal-(Node|DB|Edge):)'
printf '%s\n' "$headers" | grep -Eq '^HTTP/[^ ]+ 200'
curl --max-time 5 -fsSG --data-urlencode 'query=sum(up)' http://192.168.100.11:9090/api/v1/query | python3 -c 'import json,sys; d=json.load(sys.stdin); v=d["data"]["result"][0]["value"][1]; print("Prometheus targets up:",v); sys.exit(0 if v=="7" else 1)'
'@
& ssh @sshOptions 'ops@192.168.100.11' $dnsCheck
if ($LASTEXITCODE -ne 0) { throw 'DNS, HTTPS or monitoring readiness failed.' }

$backupCheck = @'
set -e
hostname
date -Is
systemctl is-active mysqld
systemctl is-enabled portal-backup.timer
systemctl list-timers portal-backup.timer --all
sudo -n test -x /usr/local/sbin/portal-backup-verify
sudo -n ls -1t /var/backups/portal | head -n 4
'@
& ssh @sshOptions 'ops@192.168.100.41' $backupCheck
if ($LASTEXITCODE -ne 0) { throw 'MySQL backup readiness failed.' }
'Read-only handoff checks passed. P13 independent replay evidence is still required.'
