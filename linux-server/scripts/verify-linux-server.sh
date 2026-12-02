#!/usr/bin/env bash
# verify-linux-server.sh
# Prints PASS/FAIL for the main hardening checks. Take a screenshot of the output for your docs.
# Run on the server:   sudo ./verify-linux-server.sh
set -uo pipefail

if [[ $EUID -ne 0 ]]; then
    echo "Run this script with sudo." >&2
    exit 1
fi

FAILS=0
check() {   # check "description" command...
    local desc="$1"; shift
    if "$@" >/dev/null 2>&1; then
        printf '  [PASS] %s\n' "$desc"
    else
        printf '  [FAIL] %s\n' "$desc"
        FAILS=$((FAILS + 1))
    fi
}

echo "== SSH =="
check "password login disabled"   bash -c "sshd -T | grep -qi '^passwordauthentication no'"
check "root login disabled"       bash -c "sshd -T | grep -qi '^permitrootlogin no'"
check "AllowUsers is set"         bash -c "sshd -T | grep -qi '^allowusers '"

echo "== Firewall and fail2ban =="
check "ufw is active"             bash -c "ufw status | grep -q 'Status: active'"
check "ufw allows 443"            bash -c "ufw status | grep -q '443'"
check "fail2ban is running"       systemctl is-active --quiet fail2ban
check "fail2ban sshd jail active" bash -c "fail2ban-client status sshd"

echo "== Web =="
check "nginx is running"          systemctl is-active --quiet nginx
check "nginx config is valid"     nginx -t
check "HTTP redirects to HTTPS"   bash -c "curl -sI http://localhost | head -n1 | grep -q 301"
check "HTTPS answers 200"         bash -c "curl -skI https://localhost | head -n1 | grep -q 200"
check "security header present"   bash -c "curl -skI https://localhost | grep -qi 'x-content-type-options: nosniff'"

echo "== Maintenance =="
check "unattended-upgrades enabled" systemctl is-enabled --quiet unattended-upgrades
check "backup timer active"         systemctl is-active --quiet backup-homelab.timer
check "at least one backup exists"  bash -c "ls /var/backups/homelab/backup_*.tar.gz"

echo
echo "== Listening ports (should be only 22, 80, 443 plus local services) =="
ss -tulpn | awk 'NR==1 || /LISTEN|UNCONN/'

echo
if [[ $FAILS -eq 0 ]]; then
    echo "All checks passed."
else
    echo "$FAILS check(s) failed."
    exit 1
fi
