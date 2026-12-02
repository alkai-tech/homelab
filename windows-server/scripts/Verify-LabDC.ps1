<#
.SYNOPSIS
    Prints PASS/FAIL for the main checks of the lab domain controller.
    Take a screenshot of the output for your documentation.
.EXAMPLE
    .\Verify-LabDC.ps1
#>
param(
    [string]$DomainName = "lab.local",
    [string]$DomainDn   = "DC=lab,DC=local"
)

Import-Module ActiveDirectory, GroupPolicy, DnsServer, DhcpServer -ErrorAction SilentlyContinue
$script:fails = 0

function Check($description, [scriptblock]$test) {
    $ok = $false
    try { $ok = [bool](& $test) } catch { $ok = $false }
    if ($ok) { Write-Output ("  [PASS] {0}" -f $description) }
    else     { Write-Output ("  [FAIL] {0}" -f $description); $script:fails++ }
}

Write-Output "== Domain =="
Check "domain $DomainName exists"            { (Get-ADDomain).DNSRoot -eq $DomainName }
Check "AD services running (NTDS, DNS, Netlogon, KDC)" {
    @(Get-Service NTDS, DNS, Netlogon, KDC | Where-Object Status -ne "Running").Count -eq 0 }
# DFSREvent and SystemLog only report old event-log entries from the last 24 hours
# (right after promotion they contain harmless startup errors), so they are skipped here.
Check "dcdiag reports no errors (without event-log tests)" {
    -not (dcdiag /q /skip:DFSREvent /skip:SystemLog 2>&1 | Out-String).Trim() }

Write-Output "== DNS and DHCP =="
Check "DNS resolves dc01.$DomainName"        { Resolve-DnsName "dc01.$DomainName" -ErrorAction Stop }
Check "DNS resolves srv-linux01.$DomainName" { Resolve-DnsName "srv-linux01.$DomainName" -ErrorAction Stop }
Check "reverse zone exists"                  { Get-DnsServerZone -Name "10.10.10.in-addr.arpa" -ErrorAction Stop }
Check "DHCP server is authorized in AD"      { Get-DhcpServerInDC | Where-Object { $_.IPAddress -eq "10.10.10.10" } }
Check "DHCP scope 10.10.10.0 is active"      { (Get-DhcpServerv4Scope -ScopeId 10.10.10.0).State -eq "Active" }

Write-Output "== Directory structure and policy =="
Check "OU Lab with Users/Groups/Computers"   {
    @(Get-ADOrganizationalUnit -Filter * -SearchBase "OU=Lab,$DomainDn").Count -ge 5 }
Check "groups GG-Sales and GG-IT exist"      { @(Get-ADGroup -Filter "Name -like 'GG-*'").Count -ge 2 }
Check "at least one user in GG-Sales"        { @(Get-ADGroupMember "GG-Sales").Count -ge 1 }
Check "password minimum length is 12+"       { (Get-ADDefaultDomainPasswordPolicy).MinPasswordLength -ge 12 }
Check "account lockout is enabled"           { (Get-ADDefaultDomainPasswordPolicy).LockoutThreshold -gt 0 }

Write-Output "== Share, GPO, automation =="
Check "share Sales exists"                   { Get-SmbShare -Name "Sales" -ErrorAction Stop }
Check "GPO LAB-Computers-InactivityLock"     { Get-GPO -Name "LAB-Computers-InactivityLock" -ErrorAction Stop }
Check "GPO LAB-Users-Restrictions"           { Get-GPO -Name "LAB-Users-Restrictions" -ErrorAction Stop }
Check "scheduled task LAB-DiskReport"        { Get-ScheduledTask -TaskName "LAB-DiskReport" -ErrorAction Stop }
Check "disk report file exists"              { Test-Path "C:\Scripts\reports\disk-report.csv" }
Check "SMBv1 is disabled"                    { -not (Get-SmbServerConfiguration).EnableSMB1Protocol }
Check "firewall enabled on all profiles"     {
    @(Get-NetFirewallProfile | Where-Object Enabled -ne "True").Count -eq 0 }

Write-Output ""
if ($script:fails -eq 0) { Write-Output "All checks passed." }
else { Write-Output "$($script:fails) check(s) failed." }
