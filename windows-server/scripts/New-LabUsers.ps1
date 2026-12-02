<#
.SYNOPSIS
    Vytvori uzivatele v Active Directory ze souboru CSV.
.EXAMPLE
    .\New-LabUsers.ps1 -CsvPath .\users.csv
#>
param(
    [Parameter(Mandatory)][string]$CsvPath,
    [string]$OuPath = "OU=Users,OU=Lab,DC=lab,DC=local",
    [string]$Domain = "lab.local"
)

Import-Module ActiveDirectory
$initialPassword = Read-Host -AsSecureString "Pocatecni heslo pro nove uzivatele"

foreach ($u in Import-Csv -Path $CsvPath) {
    if (Get-ADUser -Filter "SamAccountName -eq '$($u.Username)'" -ErrorAction SilentlyContinue) {
        Write-Warning "Uzivatel $($u.Username) uz existuje, preskakuji."
        continue
    }
    try {
        New-ADUser -Name "$($u.FirstName) $($u.LastName)" `
            -GivenName $u.FirstName -Surname $u.LastName `
            -SamAccountName $u.Username `
            -UserPrincipalName "$($u.Username)@$Domain" `
            -Path $OuPath -AccountPassword $initialPassword `
            -Enabled $true -ChangePasswordAtLogon $true
        Add-ADGroupMember -Identity $u.Group -Members $u.Username
        Write-Output "Vytvoren: $($u.Username) ve skupine $($u.Group)"
    }
    catch {
        Write-Error "Chyba u $($u.Username): $_"
    }
}
