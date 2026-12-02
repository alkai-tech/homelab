# Linux server (Ubuntu Server 24.04)

Zpevněný webový server `srv-linux01` (10.10.10.20) v laboratorní síti.

## Soubory

| Soubor | Kam nainstalovat |
| --- | --- |
| `configs/netplan.yaml` | `/etc/netplan/50-cloud-init.yaml` |
| `configs/00-hardening.conf` | `/etc/ssh/sshd_config.d/00-hardening.conf` |
| `configs/sshd.local` | `/etc/fail2ban/jail.d/sshd.local` |
| `configs/nginx-homelab.conf` | `/etc/nginx/sites-available/homelab` |
| `configs/backup-homelab.service`, `.timer` | `/etc/systemd/system/` |
| `scripts/backup-homelab.sh` | `/usr/local/bin/backup-homelab.sh` |

## Postup (stručně)

1. Nainstalovat Ubuntu Server, nastavit hostname `srv-linux01`, nainstalovat OpenSSH server.
2. Statická IP na host-only adaptéru (netplan), `sudo netplan try`.
3. SSH klíče, použít `00-hardening.conf`, zkontrolovat pomocí `sudo sshd -t` a `sudo sshd -T`.
4. Firewall:
   ```bash
   sudo ufw default deny incoming
   sudo ufw default allow outgoing
   sudo ufw allow from 10.10.10.0/24 to any port 22 proto tcp
   sudo ufw allow 80/tcp
   sudo ufw allow 443/tcp
   sudo ufw enable
   ```
5. `fail2ban` s konfigurací `sshd.local`.
6. Nginx, self-signed certifikát (OpenSSL), konfigurace webu, `sudo nginx -t`.
7. `unattended-upgrades`, záložní skript a systemd timer.

## Ověření

```bash
sudo ufw status verbose
sudo fail2ban-client status sshd
curl -I http://10.10.10.20
curl -kI https://10.10.10.20
systemctl list-timers --all | grep backup
```

## Řešení problémů

Problémy, na které jsem narazil při stavbě serveru, a jak jsem je vyřešil.

Nešlo nastavit druhý síťový adaptér ve VirtualBoxu
Příznak: adaptér 2 se nepodařilo zapnout ani připojit k síti.
Příčina: host-only síť ještě neexistovala a VM nebyla vypnutá.
Oprava: vytvořil jsem host-only síť v Network Manageru (10.10.10.1/24, DHCP vypnuté), VM jsem vypnul a adaptér 2 k síti připojil.


Statická IP se neaplikovala, netplan try hlásil „expected mapping“
Příznak: ip -br address ukazoval u enp0s8 jen IPv6 link-local adresu a netplan skončil chybou.
Příčina: špatné odsazení v YAML souboru
Oprava: připojil jsem se přes SSH s přesměrováním portu NAT (127.0.0.1:2222 na port 22), abych mohl konfiguraci vložit, zkontroloval ji příkazem cat -A a použil netplan try. Zároveň jsem vypnul síťovou konfiguraci cloud-init, aby soubor po restartu nepřepsal.


ssh: connect to host 10.10.10.20 port 22: Connection refused
Příznak: server odpovídal, ale SSH odmítl spojení.
Příčina: na portu 22 nic neposlouchalo, SSH služba neběžela.
Oprava: sudo systemctl enable --now ssh a kontrola ss -tlnp | grep :22.


Permission denied (publickey,password)
Příznak: přihlášení bylo odmítnuto, i když heslo bylo správné.
Příčina: ssh použil jako výchozí jméno můj Windows účet.
Oprava: přihlášení se jménem uživatele: ssh alkai@10.10.10.20.


scp: stat local "linux-server/scripts": No such file or directory
Příznak: kopírování skriptů na server selhalo.
Příčina: příkaz jsem spustil mimo složku repozitáře a PowerShell nerozbaluje zástupné znaky jako *.sh.
Oprava: přešel jsem do složky repozitáře a zkopíroval celý adresář příkazem scp -r.


Setup skript skončil s hláškou, že soubor authorized_keys chybí nebo je prázdný; verify skript hlásil mnoho FAIL
Příznak: skript se zastavil hned na začátku a verify ukazoval samé chyby.
Příčina: je to záměrná pojistka, skript odmítne zakázat přihlášení heslem bez SSH klíče. Verify selhal, protože se zatím nic nenastavilo.
Oprava: nejdřív jsem na server nahrál veřejný klíč a pak jsem skript spustil znovu.


Permission denied (publickey) poté, co skript zakázal přihlášení heslem
Příznak: přes SSH jsem se nepřihlásil, protože server klíč nepřijal.
Příčina: nahraný klíč nefungoval.
Oprava: z konzole VM jsem dočasně znovu povolil přihlášení heslem, veřejný klíč nahrál jako soubor přes scp (předání z PowerShellu přes rouru může změnit kódování a konce řádků), otestoval ho s -o PasswordAuthentication=no a přihlášení heslem znovu zakázal.


Spojení přes SSH vypršelo po zapnutí firewallu
Příznak: Connection timed out místo odpovědi serveru.
Příčina: ufw povoluje SSH jen ze sítě 10.10.10.0/24.
Oprava: zkontroloval jsem adresu host-only adaptéru svého PC (ipconfig) a pravidla firewallu (ufw status numbered).

sudo: ./setup-linux.server.sh: command not found
Příznak: příkaz nebyl nalezen.
Příčina: překlep v názvu skriptu (tečka místo pomlčky).
Oprava: používám doplňování klávesou Tab.


## Co jsem se naučil

Před zákazem přihlášení heslem vždy otestuji přihlášení klíčem a nechám otevřenou konzoli nebo druhou SSH relaci.

refused a timed out znamenají něco jiného: refused = počítač odpovídá, ale služba neposlouchá; timeout = pakety se zahazují nebo počítač není dosažitelný (firewall nebo síť).

Každé zpevnění ověřuji příkazem (sshd -T, ufw status, curl -kI), nepředpokládám, že funguje.