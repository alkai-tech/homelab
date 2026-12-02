<#
.SYNOPSIS
    Vypise a ulozi povolene ucty, ktere se dlouho neprihlasily.
.EXAMPLE
    .\Get-InactiveAccounts.ps1 -Days 60
#>
param(
    [int]$Days = 90,
    [string]$ReportPath = "C:\Scripts\reports\inactive-accounts.csv"
)

Import-Module ActiveDirectory
$cutoff = (Get-Date).AddDays(-$Days)

$result = Get-ADUser -Filter 'Enabled -eq $true' -Properties LastLogonDate |
    Where-Object { -not $_.LastLogonDate -or $_.LastLogonDate -lt $cutoff } |
    Select-Object Name, SamAccountName, LastLogonDate, DistinguishedName |
    Sort-Object LastLogonDate

$result | Export-Csv -Path $ReportPath -NoTypeInformation -Encoding UTF8
Write-Output "Nalezeno uctu: $(@($result).Count). Report: $ReportPath"
