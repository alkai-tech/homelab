# Windows Server 2022

Doménový řadič `DC01` (10.10.10.10), doména `lab.local`. Klient s Windows 11 `CLIENT01` je plánovaný.

## Obsah

- `scripts/Setup-DC-Stage1.ps1`: přejmenování serveru, statická IP, instalace rolí, vytvoření domény
- `scripts/Setup-DC-Stage2.ps1`: DNS, DHCP, OU, skupiny, politika hesel, sdílená složka, GPO, plánovaná úloha
- `scripts/Verify-LabDC.ps1`: kontrola stavu doménového řadiče (PASS / FAIL)
- `scripts/New-LabUsers.ps1` + `scripts/users.csv`: vytvoření uživatelů z CSV (smyšlená data)
- `scripts/Get-InactiveAccounts.ps1`: report povolených účtů bez nedávného přihlášení
- `scripts/Get-DiskReport.ps1`: report volného místa na discích, spouští se denně jako plánovaná úloha
- `screenshots/`: důkaz, že věci fungují (přidej vlastní)

Skripty jsou záměrně jen v ASCII (Windows PowerShell 5.1 čte soubory bez BOM jako ANSI).

## Postup (stručně, PowerShell jako správce)

1. Nainstalovat Windows Server 2022, přejmenovat na `DC01`, aktualizovat, nastavit statickou IP `10.10.10.10/24` na host-only adaptéru.
2. Role a povýšení na doménový řadič:
   ```powershell
   Install-WindowsFeature -Name AD-Domain-Services, DNS, DHCP -IncludeManagementTools
   Install-ADDSForest -DomainName "lab.local" -DomainNetbiosName "LAB" -InstallDns:$true `
     -SafeModeAdministratorPassword (Read-Host -AsSecureString "DSRM password") -Force
   ```
3. DNS záznamy a zpětná zóna, autorizace DHCP a rozsah adres `10.10.10.100-150`.
4. OU `Lab` s podjednotkami `Users`, `Groups`, `Computers`, `Servers`; skupiny `GG-Sales`, `GG-IT`; politika hesel a zamykání účtů; samostatný admin účet.
5. Sdílená složka `\\dc01.lab.local\Sales` s oprávněními NTFS pro `GG-Sales`.
6. GPO: `LAB-Computers-InactivityLock`, `LAB-Users-Restrictions`.
7. Připojení `CLIENT01` do domény a ověření (`gpresult /r`, přístup ke sdílené složce) – plánováno.

## Ověření

```powershell
dcdiag /q
Get-ADDomain | Select-Object Name, DNSRoot
Get-DhcpServerv4Scope
Get-GPO -All | Select-Object DisplayName, GpoStatus
Get-SmbShareAccess -Name Sales
```

## Řešení problémů

(Sem vlož sekci „Řešení problémů“ pro Windows ze souboru `readme-troubleshooting-cz.md`.)

## Řešení problémů

VirtualBox: Could not open the medium ... DC01.vdi (VERR_FILE_NOT_FOUND)
Příznak: VM se nespustila, VirtualBox nenašel virtuální disk.
Příčina: v registru VirtualBoxu zůstal záznam o disku, který na disku už neexistoval.
Oprava: odstranil jsem chybějící disk ve Virtual Media Manageru, smazal zbylou složku VM a VM vytvořil znovu.


Nebylo jak dostat skripty do virtuálního stroje
Příznak: VM neměla schránku ani sdílenou složku.
Příčina: nebyly nainstalované doplňky hosta (Guest Additions).
Oprava: nainstaloval jsem Guest Additions, přidal sdílenou složku (\\VBOXSVR\scripts) a zkopíroval skripty do C:\Scripts.


Windows Update trval dlouho
Příznak: instalace aktualizací běžela desítky minut.
Příčina: je to u čerstvé instalace normální.
Oprava: nechal jsem probíhající instalaci doběhnout (bez tvrdého vypnutí VM) a další kola aktualizací jsem časově omezil.


Setup-DC-Stage2.ps1: Cannot overwrite the item ... with itself
Příznak: skript skončil chybou na posledním kroku.
Příčina: chyba skriptu. Při spuštění z C:\Scripts kopíroval soubory sám na sebe a nastavení $ErrorActionPreference = "Stop" ho ukončilo.
Oprava: plánovanou úlohu jsem dokončil ručně a skript jsem opravil tak, aby kopírování přeskočil, pokud už běží z C:\Scripts.


Verify-LabDC.ps1 hlásil FAIL u skupiny GG-Sales, i když v ní byl člen
Příznak: kontrola „aspoň jeden uživatel ve skupině“ selhala.
Příčina: ve Windows PowerShellu vrací .Count u jediného výsledku z Get-ADGroupMember prázdnou hodnotu.
Oprava: výsledek jsem obalil do @(...).


Uživatel z CSV chyběl ve skupině
Příznak: ve skupině byl jen jeden ze dvou očekávaných uživatelů.
Příčina: přidání do skupiny při prvním běhu selhalo. K tomu doménová politika hesel (12 znaků a složitost) odmítá slabá počáteční hesla.
Oprava: uživatele jsem přidal ručně příkazem Add-ADGroupMember a používám silné počáteční heslo.


dcdiag selhal v testech DFSREvent a SystemLog
Příznak: výpis obsahoval chyby DHCP a upozornění na SYSVOL.
Příčina: tyto testy čtou staré záznamy v event logu z posledních 24 hodin. Šlo o chyby DHCP z doby před autorizací serveru v AD a neškodnou zprávu Kernel-ShimEngine.
Oprava: ověřil jsem aktuální stav (Get-Service dhcpserver, Get-DhcpServerInDC, Get-DhcpServerv4Scope) a v ověřovacím skriptu jsem tyto dva testy vynechal s komentářem.

## Co jsem se naučil

dcdiag hlásí i staré události, proto nejdřív zjistím, co je aktuální, než usoudím na skutečnou závadu.
Skripty mají být idempotent a ověřené samostatným kontrolním skriptem.
Ke každé opravě skriptu si dělám poznámku, co původně nefungovalo.
