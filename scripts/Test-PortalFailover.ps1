$ErrorActionPreference='Stop'
$opts=@('-i',"$env:USERPROFILE/.ssh/portal-oe-lab-ed25519",'-o','BatchMode=yes','-o','StrictHostKeyChecking=yes','-o','UserKnownHostsFile=D:/study/portal-vms/install/known_hosts')
$ev='D:/study/infra-p1/evidence'
$dns='ops@192.168.100.11'
function Run-Node([int]$ip,[string]$cmd,[string]$file) {
 $raw=@(& ssh @opts "ops@192.168.100.$ip" $cmd 2>&1)
 $exit=$LASTEXITCODE
 if($file){$raw | Out-File -FilePath "$ev/$file" -Append -Encoding utf8}
 if($exit){throw "Node .$ip command failed ($exit): $cmd"}
 return $raw
}
function Start-Probe([string]$file) {
 Start-Job -ArgumentList $opts,$dns,"$ev/$file" -ScriptBlock {
  param($ssh,$client,$dest)
  & ssh @ssh $client 'bash /home/ops/check-portal-http.sh probe 30' 2>&1 | Out-File -FilePath $dest -Encoding utf8
  if($LASTEXITCODE){throw 'Continuous probe failed'}
 }
}
try {
 Run-Node 32 'hostname; date -Is; sudo systemctl stop nginx' 'P03-P08/web-failure.txt' | Out-Null
 Start-Sleep -Seconds 10
 Run-Node 11 'bash /home/ops/check-portal-http.sh only-web01' 'P03-P08/web-failure.txt' | Out-Null
} finally {
 Run-Node 32 'hostname; date -Is; sudo systemctl start nginx; systemctl is-active nginx' 'P03-P08/web-failure.txt' | Out-Null
}
Start-Sleep -Seconds 11
Run-Node 11 'bash /home/ops/check-portal-http.sh distribution' 'P03-P08/web-recovery.txt' | Out-Null

$probe=Start-Probe 'P03-P08/vip-probe.txt'
Start-Sleep -Seconds 3
try {
 $before=Run-Node 21 'hostname; date -Is; ip -4 -br address show ens33' 'P03-P08/vip-switch.txt'
 if(-not ($before -match '192\.168\.100\.100/24')){throw 'Expected starting VIP holder on LB01'}
 Run-Node 21 'date -Is; sudo systemctl stop keepalived; ip -4 -br address show ens33' 'P03-P08/vip-switch.txt' | Out-Null
 Start-Sleep -Seconds 5
 $primary=Run-Node 21 'hostname; date -Is; ip -4 -br address show ens33' 'P03-P08/vip-switch.txt'
 $secondary=Run-Node 22 'hostname; date -Is; ip -4 -br address show ens33' 'P03-P08/vip-switch.txt'
 if(($primary -match '192\.168\.100\.100/24') -or -not ($secondary -match '192\.168\.100\.100/24')) {throw 'VIP did not move exclusively'}
 $probe | Wait-Job | Receive-Job
 if ($probe.State -ne 'Completed') {throw 'Probe job failed'}
} finally {
 Run-Node 21 'hostname; date -Is; sudo systemctl start keepalived' 'P03-P08/vip-switch.txt' | Out-Null
}
$events=Get-Content "$ev/P03-P08/vip-probe.txt" | Where-Object {$_ -match '^\d{13} '}
$observed=@($events | Where-Object {$_ -match ' 200 portal-lb02'})
if(-not $observed.Count){throw 'Backup HTTP response was not observed'}
$previous=@($events | Where-Object {$_ -match ' 200 portal-lb01'} | Select-Object -Last 1)
if(-not $previous.Count){throw 'Primary HTTP response was not observed'}
$gap=[long]($observed[0].Split(' ')[0])-[long]($previous[0].Split(' ')[0])
if($gap -lt 0 -or $gap -gt 30000){throw "VIP switch measured gap: $gap ms"}
"Last primary success to first backup success: $gap ms" | Tee-Object -FilePath "$ev/P03-P08/vip-switch.txt" -Append
Start-Sleep -Seconds 4
foreach($ip in 21,22){
 Run-Node $ip 'hostname; date -Is; ip -4 -br addr show ens33; sudo tail -n 4 /var/log/nginx/portal-access.log; sudo logrotate -d /etc/logrotate.conf 2>&1 | grep -E "nginx|error:" | head -16' 'P11-P14-observation.txt' | Out-Null
}

$probe=Start-Probe 'P09-P10/replica-fallback-probe.txt'
Start-Sleep -Seconds 3
try {
 Run-Node 42 'hostname; date -Is; sudo systemctl stop mysqld' 'P09-P10/replica-fallback-control.txt' | Out-Null
 $probe | Wait-Job | Receive-Job
 if ($probe.State -ne 'Completed') {throw 'Replica fallback probe failed'}
} finally {
 Run-Node 42 'hostname; date -Is; sudo systemctl start mysqld; systemctl is-active mysqld' 'P09-P10/replica-fallback-control.txt' | Out-Null
}
$success=@(Get-Content "$ev/P09-P10/replica-fallback-probe.txt" | Where-Object {$_ -match '^\d{13} 200 .* primary$'})
if(-not $success.Count){throw 'Primary read fallback was not observed'}
"Fallback observed: $($success.Count) successful samples"
