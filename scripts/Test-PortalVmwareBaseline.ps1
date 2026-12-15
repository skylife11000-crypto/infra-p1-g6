$ErrorActionPreference='Stop'
[Console]::OutputEncoding=[Text.Encoding]::UTF8
$Host.UI.RawUI.WindowTitle='openEuler Guest Baseline Evidence'
$lab='D:/study/portal-vms'
$ev='D:/study/infra-p1/evidence/base'
$vmrun='D:/VMware/vmrun.exe'
$key=Join-Path ([Environment]::GetFolderPath('UserProfile')) '.ssh/portal-oe-lab-ed25519'
$sshOptions=@('-i',$key,'-o',"UserKnownHostsFile=$lab/install/known_hosts",'-o','StrictHostKeyChecking=yes','-o','IdentitiesOnly=yes','-o','BatchMode=yes','-o','ConnectTimeout=5')
$nodes=[ordered]@{ dns01=11; lb01=21; lb02=22; web01=31; web02=32; db01=41; db02=42 }
$checks=[ordered]@{
 '01-hosts-ip'=@'
set -eu
ip -br addr
ip -4 route
grep -A8 '^# BEGIN infra-p1' /etc/hosts
for n in 1 11 21 22 31 32 41 42; do
  ping -c 1 -W 2 "192.168.100.$n" >/dev/null
  printf 'reachable 192.168.100.%s\n' "$n"
done
'@
 '02-ops-ssh'=@'
set -eu
id
sudo -n id
sudo -n sshd -T | grep -E '^(permitrootlogin|passwordauthentication|pubkeyauthentication|allowusers) '
sudo -n sshd -T | grep -Fx 'permitrootlogin no'
getenforce
sudo -n firewall-cmd --get-active-zones
sudo -n firewall-cmd --list-all
'@
 '03-chrony'=@'
set -eu
systemctl is-active chronyd
if [ "$(hostname -s)" != portal-dns01 ]; then
  chronyc waitsync 10 1 0 2
  chronyc -n sources | grep -E '\^\*[[:space:]]+192\.168\.100\.11'
fi
chronyc tracking
chronyc -n sources -v
'@
 '04-local-yum'=@'
set -eu
findmnt /srv/openeuler
sudo -n dnf repolist --enabled
sudo -n dnf makecache --refresh
'@
}
$ok=$true
foreach ($check in $checks.Keys) {
  $file="$ev/$check.txt"
  Clear-Content -LiteralPath $file -ErrorAction SilentlyContinue
  foreach ($role in $nodes.Keys) {
    $ip="192.168.100.$($nodes[$role])"
    $remote="set -e; hostname; date -Is; cat /etc/openEuler-release; " + $checks[$check].Replace("`r",'')
    $raw=@(& ssh @sshOptions "ops@$ip" $remote 2>&1)
    $exit=$LASTEXITCODE
    $raw | Out-File -FilePath $file -Encoding utf8 -Append
    "$ip exit=$exit" | Tee-Object -FilePath $file -Append
    if ($exit -ne 0) { $ok=$false }
  }
}
if (-not $ok) { throw 'At least one guest check failed. Inspect evidence before taking snapshots.' }
if ($env:PORTAL_CAPTURE_SNAPSHOTS -eq '1') {
  $snapshot='snap-base-20261215'
  $snapshotLog="$ev/05-snapshots.txt"
  "$(hostname) $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss zzz')" | Set-Content -LiteralPath $snapshotLog
  foreach ($role in $nodes.Keys) {
    $node="portal-$role"
    $vmx="$lab/$node/$node.vmx"
    $before=@(& $vmrun -T ws listSnapshots $vmx)
    if (-not ($before -contains $snapshot)) {
      & ssh @sshOptions "ops@192.168.100.$($nodes[$role])" 'sudo -n systemctl poweroff --no-block'
      for ($wait=0; $wait -lt 30; $wait++) {
        $online=@(& $vmrun -T ws list) -match [regex]::Escape("$node.vmx")
        if (-not $online) { break }
        Start-Sleep -Seconds 2
      }
      if ($online) { throw "The guest did not power off: $node" }
      & $vmrun -T ws snapshot $vmx $snapshot
      if ($LASTEXITCODE) { throw "Snapshot failed: $node" }
      & $vmrun -T ws start $vmx nogui
      if ($LASTEXITCODE) { throw "Restart failed: $node" }
    }
    $after=@(& $vmrun -T ws listSnapshots $vmx)
    if ($LASTEXITCODE -or -not ($after -contains $snapshot)) { throw "Snapshot verification failed: $node" }
    "$node  $snapshot  verified" | Tee-Object -FilePath $snapshotLog -Append
  }
}
