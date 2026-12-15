$ErrorActionPreference = 'Stop'
$Host.UI.RawUI.WindowTitle = 'openEuler VMware Evidence'
$lab = 'D:/study/portal-vms'
$evidence = 'D:/study/infra-p1/evidence/base'
$nodes = @(
    'portal-dns01,192.168.100.11,40'
    'portal-lb01,192.168.100.21,20'
    'portal-lb02,192.168.100.22,20'
    'portal-web01,192.168.100.31,20'
    'portal-web02,192.168.100.32,20'
    'portal-db01,192.168.100.41,40'
    'portal-db02,192.168.100.42,40'
)
$running = @(& 'D:/VMware/vmrun.exe' -T ws list)
$platform = (Get-ItemProperty 'HKLM:/SOFTWARE/WOW6432Node/VMware, Inc./VMware Workstation').ProductVersion
$summary = @("Host: $(hostname)    Time: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss zzz')")
$summary += "VMware Workstation $platform | VMnet1 (host-only) | VMX/VMDK inventory"
$summary += ''
$summary += ('{0,-17} {1,-15} {2,4} {3,8} {4,8} {5,8}' -f 'VM','Planned IPv4','CPU','RAM MiB','Disk GiB','State')
foreach ($entry in $nodes) {
    $node, $ip, $size = $entry.Split(',')
    $file = "$lab/$node/$node.vmx"
    $disk = "$lab/$node/$node.vmdk"
    $cfg = Get-Content -LiteralPath $file -Raw
    $cpu = [regex]::Match($cfg, '(?m)^numvcpus = "([^"]+)"').Groups[1].Value
    $mem = [regex]::Match($cfg, '(?m)^memsize = "([^"]+)"').Groups[1].Value
    $diskInfo = [IO.File]::Open($disk, 'Open', 'Read', 'ReadWrite')
    try {
        $diskHeader = [byte[]]::new(65536)
        $bytesRead = $diskInfo.Read($diskHeader, 0, $diskHeader.Length)
        $descriptor = [Text.Encoding]::ASCII.GetString($diskHeader, 0, $bytesRead)
        $sectors = [regex]::Match($descriptor, '(?m)^RW (\d+) SPARSE').Groups[1].Value
        if ([long]$sectors / 2097152 -ne [int]$size) { throw "Disk capacity mismatch on $node" }
    } finally {
        $diskInfo.Dispose()
    }
    $state = if ($running -match [regex]::Escape("$node.vmx")) { 'running' } else { 'off' }
    if ($cfg -notmatch '(?m)^ethernet0.vnet = "VMnet1"') { throw "Unexpected network on $node" }
    $summary += ('{0,-17} {1,-15} {2,4} {3,8} {4,8} {5,8}' -f $node,$ip,$cpu,$mem,$size,$state)
}
$summary += ''
$summary += 'The address column is the installation plan. Guest IPs are verified by SSH separately.'
$summary | Tee-Object -FilePath "$evidence/00-vmware-inventory.txt"
