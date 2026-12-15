#Requires -RunAsAdministrator
<#
.SYNOPSIS
    一键配置 Windows 本机（宿主机）直连校园门户高可用集群（选题一）
.DESCRIPTION
    1. 为 VMware Network Adapter VMnet1 (192.168.100.1) 配置主备 DNS: 192.168.100.11, 192.168.100.42
    2. 将本组公开实验 CA (lab-ca.crt) 静默导入本机受信任根证书存储 (LocalMachine\Root)，浏览器访问 HTTPS 无安全警告
    3. 自动执行本机 DNS 解析、HTTP 301、HTTPS 200 及 Prometheus 看板连通性核验
#>

$ErrorActionPreference = 'Stop'
$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$repoRoot  = Split-Path -Parent $scriptDir
$caPath    = Join-Path $repoRoot "evidence\E05\lab-ca.crt"

if (-not (Test-Path $caPath)) {
    throw "未找到实验 CA 证书: $caPath"
}

Write-Output "[1/3] 配置 VMnet1 主备 DNS (192.168.100.11, 192.168.100.42)..."
$vmnet = Get-NetIPAddress -IPAddress "192.168.100.1" -ErrorAction Stop | Select-Object -First 1
Set-DnsClientServerAddress -InterfaceIndex $vmnet.InterfaceIndex -ServerAddresses @("192.168.100.11", "192.168.100.42")
Clear-DnsClientCache
Get-DnsClientServerAddress -InterfaceIndex $vmnet.InterfaceIndex -AddressFamily IPv4 | Format-Table -AutoSize

Write-Output "[2/3] 静默导入实验 CA 证书到 LocalMachine\Root..."
$cert = Import-Certificate -FilePath $caPath -CertStoreLocation "Cert:\LocalMachine\Root"
Write-Output ("已导入 CA: " + $cert.Subject + " | Thumbprint=" + $cert.Thumbprint)

Write-Output "[3/3] 执行本机直连核验（绕过系统代理）..."
Resolve-DnsName -Name "www.portal.edu.cn" -Type A | Select-Object Name, IPAddress, TTL | Format-Table -AutoSize
curl.exe --noproxy '*' -sI http://www.portal.edu.cn/ | Select-String -Pattern "HTTP/|Location:"
curl.exe --noproxy '*' --ssl-no-revoke -sI --cacert $caPath https://www.portal.edu.cn/ | Select-String -Pattern "HTTP/|Server:|X-Portal-"
curl.exe --noproxy '*' -s -o NUL -w "Prometheus_HTTP_Code=%{http_code}`n" http://192.168.100.11:9090/consoles/portal.html

Write-Output "`n[提示] 若本机开启了代理软件，请确保代理绕过规则包含 192.168.100.* 与 *.portal.edu.cn，随后可在浏览器直接打开："
Write-Output "  - 门户首页: https://www.portal.edu.cn/"
Write-Output "  - 双活入口: https://dual.portal.edu.cn/"
Write-Output "  - 监控看板: http://192.168.100.11:9090/consoles/portal.html"
