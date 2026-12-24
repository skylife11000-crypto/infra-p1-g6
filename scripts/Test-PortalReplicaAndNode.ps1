$ErrorActionPreference='Stop'
$opt=@('-i',"$env:USERPROFILE/.ssh/portal-oe-lab-ed25519",'-o','BatchMode=yes','-o','StrictHostKeyChecking=yes','-o','UserKnownHostsFile=D:/study/portal-vms/install/known_hosts')
$root='D:/study/infra-p1/evidence'
$run='D:/VMware/vmrun.exe'
$vm='D:/study/portal-vms/portal-lb01/portal-lb01.vmx'
$tag='replica-probe-'+(Get-Date -Format 'yyyyMMddHHmmss')
function Invoke-Lab([int]$ip,[string]$command,[string]$file) {
 $encoded=[Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($command.Replace("`r","")))
 $result=@(& ssh.exe @opt "ops@192.168.100.$ip" "echo $encoded | base64 -d | timeout 60 bash -e")
 $status=$LASTEXITCODE
 $result | Out-File -FilePath "$root/$file" -Append -Encoding utf8
 if($status){throw "Guest .$ip verification failed: $status"}
 return $result
}
$baseReq="set -o pipefail; hostname; date -Is; curl --cacert /home/ops/site.crt -fsSI https://www.portal.edu.cn/ | grep -Ei '^(HTTP/|X-Portal-(Node|DB):)'"
$baseCheck=Invoke-Lab 11 $baseReq 'P09-P10/replication-entry.txt'
if(-not ($baseCheck -match 'X-Portal-DB: replica')){throw 'Baseline home page did not read from replica'}
$request="set -o pipefail; hostname; date -Is; curl --cacert /home/ops/site.crt -fsS -L --max-redirs 1 -b '' -D - -o /dev/null --data-urlencode 'message=$tag' https://www.portal.edu.cn/feedback | grep -Ei '^(HTTP/|Location:|X-Portal-(Node|DB):)'"
$posted=Invoke-Lab 11 $request 'P09-P10/replication-entry.txt'
if(-not ($posted -match ' 303 ') -or -not ($posted -match 'Location: /\?sent=1') -or -not ($posted -match ' 200 ') -or -not ($posted -match 'X-Portal-DB: primary')){throw 'Application write/read-primary evidence missing'}
$spoofReq=@'
set -eo pipefail; curl --cacert /home/ops/site.crt -fsSi 'https://www.portal.edu.cn/?sent=1' | awk '/^(HTTP\/|X-Portal-(Node|DB):)/ {print} /留言已提交/ {hits++} END {print "spoof_banner=" hits+0}'
'@
$spoof=Invoke-Lab 11 $spoofReq 'P09-P10/replication-entry.txt'
if(-not ($spoof -match 'X-Portal-DB: replica') -or -not ($spoof -match 'spoof_banner=0')){throw 'Cookie-less /?sent=1 unexpectedly read primary or showed receipt'}
$select="hostname; date -Is; sudo mysql --protocol=SOCKET --socket=/var/lib/mysql/mysql.sock -uroot -e `"SHOW REPLICA STATUS\\G; SELECT message FROM portal.feedback WHERE message='$tag';`""
$replica=Invoke-Lab 42 $select 'P09-P10/replication-entry.txt'
if(-not ($replica -match 'Replica_IO_Running: Yes') -or -not ($replica -match 'Replica_SQL_Running: Yes') -or -not ($replica -match 'Seconds_Behind_Source: 0') -or -not ($replica -match $tag)){throw 'Replica evidence missing'}
$dual=Invoke-Lab 11 'hostname; date -Is; dig +short www.portal.edu.cn; dig +short dual.portal.edu.cn; for a in 100 101; do curl --cacert /home/ops/site.crt -fsSI --resolve "dual.portal.edu.cn:443:192.168.100.$a" https://dual.portal.edu.cn/ | grep -Ei "HTTP/|x-portal-edge"; done' 'E01-dual-vip.txt'
if(-not ($dual -match 'portal-lb01') -or -not ($dual -match 'portal-lb02')){throw 'Dual VIP distinct holders not observed'}

$probe=Start-Job -ArgumentList $opt,$root -ScriptBlock {
 param($ssh,$outdir)
 & ssh @ssh ops@192.168.100.11 'bash /home/ops/check-portal-http.sh probe 34' 2>&1 | Out-File "$outdir/P12-node-outage-probe.txt" -Encoding utf8
}
Start-Sleep -Seconds 3
$off=$false
try {
 Invoke-Lab 21 'hostname; date -Is; ip -4 -br addr show ens33; sudo systemctl poweroff --no-block' 'P12-node-outage.txt' | Out-Null
 for($i=0;$i -lt 15;$i++){
  if(-not ((& $run list) -match 'portal-lb01\.vmx')){$off=$true;break}
  Start-Sleep -Milliseconds 700
 }
 if(-not $off){throw 'VMware did not confirm LB01 powered off'}
 "VMware confirmed LB01 powered off at $(Get-Date -Format o)" | Add-Content "$root/P12-node-outage.txt"
 $hold=Invoke-Lab 22 'hostname; date -Is; ip -4 -br addr show ens33' 'P12-node-outage.txt'
 if(-not ($hold -match '192\.168\.100\.100/24.*192\.168\.100\.101/24' -or $hold -match '192\.168\.100\.101/24.*192\.168\.100\.100/24')){throw 'Both VIPs did not reach LB02'}
 $after=Invoke-Lab 11 'hostname; date -Is; for a in 100 101; do curl --cacert /home/ops/site.crt -fsSI --resolve "dual.portal.edu.cn:443:192.168.100.$a" https://dual.portal.edu.cn/ | grep -Ei "HTTP/|x-portal-edge"; done' 'E01-dual-vip.txt'
 if(@($after -match 'X-Portal-Edge: portal-lb02').Count -ne 2){throw 'Both dual VIPs should give successful LB02 responses'}
} finally {
 if($off -or -not ((& $run list) -match 'portal-lb01\.vmx')) {
  & $run start $vm nogui
  if($LASTEXITCODE){throw 'LB01 boot request failed'}
 }
}
$probe | Wait-Job | Receive-Job
