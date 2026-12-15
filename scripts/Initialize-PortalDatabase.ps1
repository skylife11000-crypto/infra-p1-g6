$ErrorActionPreference='Stop'
$vault="$env:USERPROFILE/.ssh/portal-mysql-app.clixml"
if(-not (Test-Path -LiteralPath $vault)){
 $new=[ordered]@{}
 foreach($name in 'app','replication'){
  $length=if($name -eq 'replication'){16}else{28}
  $new[$name]=ConvertTo-SecureString -AsPlainText -Force -String ([Convert]::ToHexString([Security.Cryptography.RandomNumberGenerator]::GetBytes($length)))
 }
 $new | Export-Clixml -LiteralPath $vault -NoClobber
}
$secrets=Import-Clixml -LiteralPath $vault
$app=[Net.NetworkCredential]::new('', $secrets.app).Password
$repl=[Net.NetworkCredential]::new('', $secrets.replication).Password
if ($app -cnotmatch '^[A-F0-9]{56}$' -or $repl -cnotmatch '^[A-F0-9]{32}$') { throw 'Invalid secret format' }
$opts=@('-i',"$env:USERPROFILE/.ssh/portal-oe-lab-ed25519",'-o','BatchMode=yes','-o','StrictHostKeyChecking=yes','-o','UserKnownHostsFile=D:/study/portal-vms/install/known_hosts')
$mysql='sudo mysql --protocol=SOCKET --socket=/var/lib/mysql/mysql.sock -uroot'
$schema=Get-Content -LiteralPath 'D:/study/infra-p1/conf/mysql/schema.sql' -Raw
$sql=@($schema)
foreach($hostIp in '192.168.100.31','192.168.100.32'){
 $sql+="CREATE USER IF NOT EXISTS 'portal_app'@'$hostIp' IDENTIFIED BY '$app';"
 $sql+="ALTER USER 'portal_app'@'$hostIp' IDENTIFIED BY '$app';"
 $sql+="GRANT SELECT ON portal.notices TO 'portal_app'@'$hostIp'; GRANT INSERT ON portal.feedback TO 'portal_app'@'$hostIp';"
}
$sql+="CREATE USER IF NOT EXISTS 'portal_repl'@'192.168.100.42' IDENTIFIED BY '$repl' REQUIRE SSL;"
$sql+="ALTER USER 'portal_repl'@'192.168.100.42' IDENTIFIED BY '$repl' REQUIRE SSL; GRANT REPLICATION SLAVE ON *.* TO 'portal_repl'@'192.168.100.42';"
$privateResult=$sql | & ssh @opts 'ops@192.168.100.41' $mysql 2>&1
if($LASTEXITCODE){throw 'Primary provisioning failed. Inspect the MySQL server status without printing credential input.'}
$channel=& ssh @opts 'ops@192.168.100.42' "$mysql -N -e 'SELECT COUNT(*) FROM performance_schema.replication_connection_configuration'"
if($LASTEXITCODE){throw 'Replica channel discovery failed'}
if($channel -contains '0'){
 $setup=@(
  "CHANGE REPLICATION SOURCE TO SOURCE_HOST='192.168.100.41', SOURCE_PORT=3306, SOURCE_USER='portal_repl', SOURCE_PASSWORD='$repl', SOURCE_AUTO_POSITION=1, SOURCE_SSL=1;",
  'START REPLICA;'
 )
 $privateResult=$setup | & ssh @opts 'ops@192.168.100.42' $mysql 2>&1
 if($LASTEXITCODE){ $privateResult | ForEach-Object { ($_ | Out-String).Replace($app,'[REDACTED]').Replace($repl,'[REDACTED]') }; throw 'Replica provisioning failed' }
}
$ro=& ssh @opts 'ops@192.168.100.42' "$mysql -e 'SET PERSIST super_read_only=ON;'"
if($LASTEXITCODE){throw 'Replica could not persist read-only mode'}
foreach($ip in 31,32){
 $ini=@('primary = 192.168.100.41','replica = 192.168.100.42','user = portal_app',"password = $app")
 $privateResult=$ini | & ssh @opts "ops@192.168.100.$ip" 'sudo install -d -o root -g nginx -m 0750 /etc/portal && sudo install -o root -g nginx -m 0640 /dev/null /etc/portal/database.ini && tr -d "\r" | sudo tee /etc/portal/database.ini >/dev/null && sudo restorecon -RF /etc/portal' 2>&1
 if($LASTEXITCODE){throw "Web database config failed .$ip"}
}
Write-Output 'Primary schema, least-privilege accounts, replica channel and web credentials configured.'
