<#
.SYNOPSIS
    Stage 1: rename server, set static IP, install roles, create the AD forest.
.DESCRIPTION
    Run in PowerShell as administrator on a fresh Windows Server 2022.
    Run it TWICE if the server is not yet named DC01:
      run 1 -> renames the computer and restarts,
      run 2 -> sets IP, installs AD DS/DNS/DHCP and promotes the server (restarts again).
    Before running: install Windows updates and switch the VM network adapter
    from NAT to the Host-only lab network (this server then has no internet).
    After the final restart log in as LAB\Administrator and run Setup-DC-Stage2.ps1.
.EXAMPLE
    .\Setup-DC-Stage1.ps1
#>
#Requires -RunAsAdministrator
param(
    [string]$ComputerName = "DC01",
    [string]$DomainName   = "lab.local",
    [string]$NetbiosName  = "LAB",
    [string]$IpAddress    = "10.10.10.10",
    [int]$PrefixLength    = 24,
    [string]$InterfaceAlias
)

$ErrorActionPreference = "Stop"

Write-Output "== Time zone =="
Set-TimeZone -Id "Central Europe Standard Time"

# --- rename (needs a restart) -------------------------------------------------
if ($env:COMPUTERNAME -ne $ComputerName) {
    Write-Output "== Renaming computer to $ComputerName and restarting =="
    Write-Output "Run this script again after the restart."
    Rename-Computer -NewName $ComputerName -Force -Restart
    return
}

# --- static IP ------------------------------------------------------------------
Write-Output "== Static IP $IpAddress/$PrefixLength =="
if (-not $InterfaceAlias) {
    $InterfaceAlias = (Get-NetAdapter | Where-Object Status -eq "Up" | Select-Object -First 1).Name
}
if (-not $InterfaceAlias) { throw "No active network adapter found." }
Write-Output "Using adapter: $InterfaceAlias"

if (-not (Get-NetIPAddress -IPAddress $IpAddress -ErrorAction SilentlyContinue)) {
    Get-NetIPAddress -InterfaceAlias $InterfaceAlias -AddressFamily IPv4 -ErrorAction SilentlyContinue |
        Remove-NetIPAddress -Confirm:$false -ErrorAction SilentlyContinue
    New-NetIPAddress -InterfaceAlias $InterfaceAlias -IPAddress $IpAddress -PrefixLength $PrefixLength | Out-Null
}
Set-DnsClientServerAddress -InterfaceAlias $InterfaceAlias -ServerAddresses $IpAddress

# --- basic security -------------------------------------------------------------
Write-Output "== Basic security (firewall, SMBv1) =="
Set-NetFirewallProfile -Profile Domain, Public, Private -Enabled True
Set-SmbServerConfiguration -EnableSMB1Protocol $false -Force

# --- roles ------------------------------------------------------------------------
Write-Output "== Installing roles =="
Install-WindowsFeature -Name AD-Domain-Services, DNS, DHCP -IncludeManagementTools | Out-Null

# --- promote ----------------------------------------------------------------------
if ((Get-CimInstance Win32_ComputerSystem).PartOfDomain) {
    Write-Output "This server is already in a domain. Nothing more to do in Stage 1."
    return
}

Write-Output "== Creating forest $DomainName (the server restarts afterwards) =="
$dsrm = Read-Host -AsSecureString "Password for Directory Services Restore Mode (DSRM) - store it in a password manager"
Import-Module ADDSDeployment
Install-ADDSForest `
    -DomainName $DomainName `
    -DomainNetbiosName $NetbiosName `
    -ForestMode "WinThreshold" `
    -DomainMode "WinThreshold" `
    -InstallDns:$true `
    -SafeModeAdministratorPassword $dsrm `
    -Force
