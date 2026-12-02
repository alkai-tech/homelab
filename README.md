# homelab

Domácí lab ve VirtualBoxu: zpevněný **Ubuntu Server 24.04** (webový server) a doména na **Windows Serveru 2022** (AD DS, DNS, DHCP, GPO), plánovaný je i klient s Windows 11. Vše je krok za krokem zdokumentováno a skripty jsou součástí repozitáře.

## Topologie

| Počítač | Role | IP |
| --- | --- | --- |
| DC01 | Windows Server 2022: AD DS, DNS, DHCP (doména `lab.local`) | 10.10.10.10 |
| srv-linux01 | Ubuntu Server 24.04: Nginx s HTTPS, zpevněné SSH | 10.10.10.20 |
| CLIENT01 | Windows 11, člen domény (plánováno) | DHCP 10.10.10.100-150 |

Laboratorní síť: host-only síť VirtualBoxu `10.10.10.0/24` (hostitel = 10.10.10.1), DHCP VirtualBoxu vypnuté, DHCP poskytuje DC01.

## Struktura repozitáře

```
homelab/
├── README.md
├── linux-server/        # SSH, ufw, fail2ban, Nginx s TLS, záloha přes systemd timer
│   ├── configs/
│   └── scripts/
├── windows-server/      # struktura AD, sdílená složka, GPO, PowerShell skripty
│   ├── scripts/
│   └── screenshots/
└── docs/                # poznámky, řešení problémů, osnova k pohovoru
```

## Co je hotové

**Linux (`linux-server/`)**
- Přihlášení přes SSH jen klíčem, zakázaný root login, `AllowUsers`
- Firewall `ufw` (SSH jen z laboratorní sítě, otevřené porty 80 a 443)
- `fail2ban` pro SSH
- Nginx s HTTPS (self-signed certifikát) a základními bezpečnostními hlavičkami
- Automatické bezpečnostní aktualizace
- Denní záloha `/etc` a kořenového adresáře webu přes systemd timer

**Windows (`windows-server/`)**
- Doména `lab.local`, DNS (zóna dopředná i zpětná), rozsah DHCP
- Struktura OU, bezpečnostní skupiny, uživatelé, politika hesel a zamykání účtů, samostatný admin účet
- Sdílená složka s oprávněními NTFS a sdílení podle skupin
- Dvě GPO (zámek při nečinnosti pro počítače, omezení pro uživatele)
- PowerShell skripty: uživatelé z CSV, report neaktivních účtů, report místa na discích (plánovaná úloha)

## Co jsem se naučil a jaké problémy jsem řešil

Zpevnění systému je riziko, ne jen seznam úkolů. Když jsem zakázal přihlášení heslem dřív, než fungoval klíč, zůstala mi chvíli jen konzole VM. Teď nejdřív testuji klíč a nechávám konzoli otevřenou.
Chybová hláška ukazuje, ve které vrstvě je problém. Connection refused, timed out a Permission denied míří na různé vrstvy (služba, síť nebo firewall, přihlášení).
Ověřovat, nepředpokládat. Používal jsem verify-linux-server.sh a Verify-LabDC.ps1 ke kontrole každého kroku a odhalily skutečné chyby v setup skriptech (kopírování souboru sám na sebe, .Count u jediného objektu), které jsem pak opravil.
Skripty s pomocí AI, otestované mnou. Setup a verify skripty vznikly s pomocí AI asistenta (Claude). Spouštěl jsem je na skutečných virtuálních strojích, ladil chyby uvedené výše a opravil nebo zdokumentoval, co nefungovalo.
Na detailech prostředí záleží. Host-only síť, chybějící schránka v konzoli VM, konce řádků a zástupné znaky v PowerShellu způsobily problémy, které se samotnými servery nesouvisely.
Problémy na straně hostitele. Nebyl nainstalovaný Git (nainstaloval jsem ho přes winget a otevřel nový terminál) a Expand-Archive bez -Force nepřepíše existující soubory (s -Force se ale přepíšou i moje úpravy).


## Další kroky

- Vlastní PKI: AD Certificate Services (offline root CA + issuing CA), certifikát pro Nginx
- Windows 11 klient v doméně
- Ansible pro Linux server
- Monitoring (Zabbix nebo Prometheus + Grafana)

## Bezpečnostní poznámka

V repozitáři nejsou uložena žádná hesla, soukromé klíče ani skutečné osobní údaje. Uživatelé v `users.csv` jsou smyšlení.


