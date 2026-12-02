<#
.SYNOPSIS
    Zkontroluje volne misto na discich a ulozi report do CSV.
.EXAMPLE
    .\Get-DiskReport.ps1 -WarnPercent 25
#>
param(
    [int]$WarnPercent = 20,
    [string]$ReportPath = "C:\Scripts\reports\disk-report.csv"
)

$report = Get-CimInstance -ClassName Win32_LogicalDisk -Filter "DriveType=3" | ForEach-Object {
    $freePct = [math]::Round(($_.FreeSpace / $_.Size) * 100, 1)
    [pscustomobject]@{
        Time        = Get-Date -Format "yyyy-MM-dd HH:mm"
        Drive       = $_.DeviceID
        SizeGB      = [math]::Round($_.Size / 1GB, 1)
        FreeGB      = [math]::Round($_.FreeSpace / 1GB, 1)
        FreePercent = $freePct
        Status      = if ($freePct -lt $WarnPercent) { "VAROVANI" } else { "OK" }
    }
}

$report | Format-Table -AutoSize
$report | Export-Csv -Path $ReportPath -NoTypeInformation -Encoding UTF8 -Append
