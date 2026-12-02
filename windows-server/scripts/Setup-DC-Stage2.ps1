<#
.SYNOPSIS
    Stage 2: DNS records, DHCP, OUs, groups, policies, file share, GPOs, scheduled task.
.DESCRIPTION
    Run in PowerShell as administrator on DC01 AFTER Stage 1 (log in as LAB\Administrator).
    Keep the other scripts (New-LabUsers.ps1, users.csv, Get-*.ps1) in the same folder.
    The script can be run again, existing objects are skipped.
.EXAMPLE
    .\Setup-DC-Stage2.ps1
#>
#Requires -RunAsAdministrator
param(
    [string]$DomainDn   = "DC=lab,DC=local",
    [string]$DomainName = "lab.local",
    [string]$Netbios    = "LAB",
    [string]$ServerIp   = "10.10.10.10",
    [string]$LinuxIp    = "10.10.10.20",
    [string]$ScopeId    = "10.10.10.0",
    [string]$ScopeStart = "10.10.10.100",
    [string]$ScopeEnd   = "10.10.10.150"
)

$ErrorActionPreference = "Stop"
Import-Module ActiveDirectory, GroupPolicy, DnsServer, DhcpServer

function Step($text) { Write-Output ""; Write-Output "=== $text ===" }

# --- DNS -------------------------------------------------------------------------
Step "DNS: Linux record and reverse zone"
if (-not (Get-DnsServerResourceRecord -ZoneName $DomainName -Name "srv-linux01" -ErrorAction SilentlyContinue)) {
    Add-DnsServerResourceRecordA -Name "srv-linux01" -ZoneName $DomainName -IPv4Address $LinuxIp
}
if (-not (Get-DnsServerZone -Name "10.10.10.in-addr.arpa" -ErrorAction SilentlyContinue)) {
    Add-DnsServerPrimaryZone -NetworkId "10.10.10.0/24" -ReplicationScope "Domain"
}

# --- DHCP ------------------------------------------------------------------------
Step "DHCP: authorize, scope, options"
if (-not (Get-DhcpServerInDC | Where-Object { $_.IPAddress -eq $ServerIp })) {
    Add-DhcpServerInDC -DnsName "$($env:COMPUTERNAME).$DomainName" -IPAddress $ServerIp
}
Add-DhcpServerSecurityGroup -ErrorAction SilentlyContinue
if (-not (Get-DhcpServerv4Scope -ScopeId $ScopeId -ErrorAction SilentlyContinue)) {
    Add-DhcpServerv4Scope -Name "Lab" -StartRange $ScopeStart -EndRange $ScopeEnd `
        -SubnetMask 255.255.255.0 -State Active
}
Set-DhcpServerv4OptionValue -ScopeId $ScopeId -DnsServer $ServerIp -DnsDomain $DomainName
Set-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\ServerManager\Roles\12" -Name ConfigurationState -Value 2
Restart-Service dhcpserver

# --- OUs and groups ---------------------------------------------------------------
Step "Active Directory: OUs and groups"
function Ensure-OU($name, $path) {
    if (-not (Get-ADOrganizationalUnit -Filter "Name -eq '$name'" -SearchBase $path -SearchScope OneLevel -ErrorAction SilentlyContinue)) {
        New-ADOrganizationalUnit -Name $name -Path $path
    }
}
Ensure-OU "Lab" $DomainDn
foreach ($ou in "Users", "Groups", "Computers", "Servers") { Ensure-OU $ou "OU=Lab,$DomainDn" }
redircmp "OU=Computers,OU=Lab,$DomainDn" | Out-Null

foreach ($g in "GG-Sales", "GG-IT") {
    if (-not (Get-ADGroup -Filter "Name -eq '$g'" -ErrorAction SilentlyContinue)) {
        New-ADGroup -Name $g -GroupScope Global -GroupCategory Security -Path "OU=Groups,OU=Lab,$DomainDn"
    }
}

# --- password policy --------------------------------------------------------------
Step "Domain password and lockout policy"
Set-ADDefaultDomainPasswordPolicy -Identity $DomainName `
    -MinPasswordLength 12 -ComplexityEnabled $true -PasswordHistoryCount 24 `
    -MaxPasswordAge "90.00:00:00" `
    -LockoutThreshold 5 -LockoutDuration "00:30:00" -LockoutObservationWindow "00:30:00"

# --- personal admin account -------------------------------------------------------
Step "Personal admin account"
$admName = Read-Host "Name for your personal admin account (for example adm-tomas), Enter = skip"
if ($admName) {
    if (-not (Get-ADUser -Filter "SamAccountName -eq '$admName'" -ErrorAction SilentlyContinue)) {
        $admPwd = Read-Host -AsSecureString "Password for $admName"
        New-ADUser -Name $admName -SamAccountName $admName -UserPrincipalName "$admName@$DomainName" `
            -Path "OU=Users,OU=Lab,$DomainDn" -AccountPassword $admPwd -Enabled $true
        Add-ADGroupMember -Identity "Domain Admins" -Members $admName
    } else {
        Write-Output "$admName already exists, skipping."
    }
}

# --- users from CSV ---------------------------------------------------------------
Step "Users from users.csv"
$csv = Join-Path $PSScriptRoot "users.csv"
$usersScript = Join-Path $PSScriptRoot "New-LabUsers.ps1"
if ((Test-Path $csv) -and (Test-Path $usersScript)) {
    & $usersScript -CsvPath $csv
} else {
    Write-Warning "users.csv or New-LabUsers.ps1 not found next to this script, skipping."
}

# --- file share ---------------------------------------------------------------------
Step "File share \\$($env:COMPUTERNAME)\Sales"
New-Item -ItemType Directory -Path "C:\Shares\Sales" -Force | Out-Null
if (-not (Get-SmbShare -Name "Sales" -ErrorAction SilentlyContinue)) {
    New-SmbShare -Name "Sales" -Path "C:\Shares\Sales" `
        -FullAccess "$Netbios\Domain Admins" -ChangeAccess "$Netbios\GG-Sales" | Out-Null
}
icacls "C:\Shares\Sales" /inheritance:r | Out-Null
icacls "C:\Shares\Sales" /grant "SYSTEM:(OI)(CI)F" "$Netbios\Domain Admins:(OI)(CI)F" "$Netbios\GG-Sales:(OI)(CI)M" | Out-Null

# --- GPOs ---------------------------------------------------------------------------
Step "Group Policy objects"
function Ensure-GPO($name, $key, $valueName, $value, $target) {
    if (-not (Get-GPO -Name $name -ErrorAction SilentlyContinue)) { New-GPO -Name $name | Out-Null }
    Set-GPRegistryValue -Name $name -Key $key -ValueName $valueName -Type DWord -Value $value | Out-Null
    try { New-GPLink -Name $name -Target $target -ErrorAction Stop | Out-Null }
    catch { Write-Output "GPO $name is already linked." }
}
Ensure-GPO "LAB-Computers-InactivityLock" `
    "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System" "InactivityTimeoutSecs" 600 `
    "OU=Computers,OU=Lab,$DomainDn"
Ensure-GPO "LAB-Users-Restrictions" `
    "HKCU\Software\Microsoft\Windows\CurrentVersion\Policies\Explorer" "NoControlPanel" 1 `
    "OU=Users,OU=Lab,$DomainDn"

# --- scripts + scheduled task -----------------------------------------------------------
Step "Copy scripts to C:\Scripts and schedule the disk report"
New-Item -ItemType Directory -Path "C:\Scripts", "C:\Scripts\reports" -Force | Out-Null
Get-ChildItem -Path $PSScriptRoot -Filter *.ps1 | Copy-Item -Destination "C:\Scripts" -Force
Copy-Item -Path $csv -Destination "C:\Scripts" -Force -ErrorAction SilentlyContinue

if (-not (Get-ScheduledTask -TaskName "LAB-DiskReport" -ErrorAction SilentlyContinue)) {
    $action  = New-ScheduledTaskAction -Execute "powershell.exe" `
        -Argument "-NoProfile -ExecutionPolicy Bypass -File C:\Scripts\Get-DiskReport.ps1"
    $trigger = New-ScheduledTaskTrigger -Daily -At 7:00
    Register-ScheduledTask -TaskName "LAB-DiskReport" -Action $action -Trigger $trigger `
        -User "SYSTEM" -RunLevel Highest | Out-Null
}
Start-ScheduledTask -TaskName "LAB-DiskReport"

Write-Output ""
Write-Output "Stage 2 finished. Verify with:  .\Verify-LabDC.ps1"
