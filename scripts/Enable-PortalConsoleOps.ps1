$ErrorActionPreference='Stop'
$lab='D:/study/portal-vms'
$key="$env:USERPROFILE/.ssh/portal-oe-lab-ed25519"
$argsSsh=@('-i',$key,'-o','BatchMode=yes','-o','StrictHostKeyChecking=yes','-o',"UserKnownHostsFile=$lab/install/known_hosts")
$vault="$env:USERPROFILE/.ssh/portal-ops-console.clixml"
$ids=11,21,22,31,32,41,42
if (-not (Test-Path -LiteralPath $vault)) {
    $passwords=[ordered]@{}
    foreach($id in $ids){
        $password='Portal!' + [Convert]::ToHexString([Security.Cryptography.RandomNumberGenerator]::GetBytes(20))
        $passwords["192.168.100.$id"]=ConvertTo-SecureString -String $password -AsPlainText -Force
    }
    $passwords | Export-Clixml -LiteralPath $vault -NoClobber
}
$passwords=Import-Clixml -LiteralPath $vault
foreach($id in $ids){
    $address="192.168.100.$id"
    $plain=[Net.NetworkCredential]::new('', $passwords[$address]).Password
    "ops:$plain" | & ssh @argsSsh "ops@$address" "tr -d '\r' | sudo -n chpasswd; sudo -n passwd -S ops; sudo -n sshd -T | grep -E '^(permitrootlogin|passwordauthentication|kbdinteractiveauthentication|allowusers) '"
    if ($LASTEXITCODE) { throw "Console account configuration failed: $address" }
    $plain=$null
}
