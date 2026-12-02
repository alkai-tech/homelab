#!/usr/bin/env bash
# setup-linux-server.sh
# One-shot hardening of the lab web server (Ubuntu Server 24.04).
# Run on the server:   sudo ADMIN_USER=<your_user> ./setup-linux-server.sh
#
# BEFORE YOU RUN IT
#  1. Static IP is configured (see ../configs/netplan.yaml).
#  2. Your SSH public key is already in ~/.ssh/authorized_keys of ADMIN_USER
#     (the script refuses to continue otherwise, so you cannot lock yourself out).
#  3. You are logged in from the lab network (SSH is allowed only from LAB_NET)
#     or from the VirtualBox console.
#
# The script is safe to run again (it overwrites its own config files).
set -euo pipefail

if [[ $EUID -ne 0 ]]; then
    echo "Run this script with sudo." >&2
    exit 1
fi

ADMIN_USER="${ADMIN_USER:-${SUDO_USER:-}}"
LAB_NET="${LAB_NET:-10.10.10.0/24}"
SERVER_IP="${SERVER_IP:-10.10.10.20}"
SERVER_FQDN="${SERVER_FQDN:-srv-linux01.lab.local}"
HOSTNAME_NEW="${HOSTNAME_NEW:-srv-linux01}"

step() { echo; echo "=== $* ==="; }

# --- safety checks ---------------------------------------------------------
[[ -n "$ADMIN_USER" ]] || { echo "Set ADMIN_USER=<your_user>." >&2; exit 1; }
id "$ADMIN_USER" >/dev/null 2>&1 || { echo "User $ADMIN_USER does not exist." >&2; exit 1; }
KEYS="/home/${ADMIN_USER}/.ssh/authorized_keys"
if [[ ! -s "$KEYS" ]]; then
    echo "ERROR: $KEYS is missing or empty." >&2
    echo "Copy your public key first (ssh-copy-id), otherwise password login would be disabled and you would be locked out." >&2
    exit 1
fi

export DEBIAN_FRONTEND=noninteractive

# --- 1. system -------------------------------------------------------------
step "Updates, hostname, timezone, packages"
apt-get update -y
apt-get full-upgrade -y
hostnamectl set-hostname "$HOSTNAME_NEW"
timedatectl set-timezone Europe/Prague
apt-get install -y ufw fail2ban nginx unattended-upgrades libpam-pwquality curl git htop tree openssl

# --- 2. password quality ---------------------------------------------------
step "Password quality (minlen 12)"
if grep -qE '^\s*minlen' /etc/security/pwquality.conf; then
    sed -i -E 's/^\s*minlen.*/minlen = 12/' /etc/security/pwquality.conf
else
    echo "minlen = 12" >> /etc/security/pwquality.conf
fi
passwd -l root >/dev/null 2>&1 || true

# --- 3. SSH hardening ------------------------------------------------------
step "SSH hardening"
cat > /etc/ssh/sshd_config.d/00-hardening.conf <<EOF
PermitRootLogin no
PasswordAuthentication no
PubkeyAuthentication yes
KbdInteractiveAuthentication no
MaxAuthTries 3
LoginGraceTime 30
X11Forwarding no
ClientAliveInterval 300
ClientAliveCountMax 2
AllowUsers ${ADMIN_USER}
EOF
sshd -t
systemctl restart ssh

# --- 4. firewall -----------------------------------------------------------
step "Firewall (ufw)"
ufw --force reset
ufw default deny incoming
ufw default allow outgoing
ufw allow from "$LAB_NET" to any port 22 proto tcp comment 'SSH from lab net'
ufw allow 80/tcp comment 'HTTP'
ufw allow 443/tcp comment 'HTTPS'
ufw logging low
ufw --force enable

# --- 5. fail2ban -----------------------------------------------------------
step "fail2ban"
cat > /etc/fail2ban/jail.d/sshd.local <<'EOF'
[sshd]
enabled  = true
mode     = aggressive
backend  = systemd
maxretry = 3
findtime = 10m
bantime  = 1h
EOF
systemctl enable --now fail2ban
systemctl restart fail2ban

# --- 6. nginx with TLS -----------------------------------------------------
step "Nginx with HTTPS (self-signed certificate)"
mkdir -p /var/www/homelab /etc/ssl/homelab
echo "<h1>${HOSTNAME_NEW} funguje</h1>" > /var/www/homelab/index.html
chown -R www-data:www-data /var/www/homelab

if [[ ! -f /etc/ssl/homelab/${HOSTNAME_NEW}.crt ]]; then
    openssl req -x509 -nodes -newkey rsa:2048 -days 365 \
        -keyout "/etc/ssl/homelab/${HOSTNAME_NEW}.key" \
        -out "/etc/ssl/homelab/${HOSTNAME_NEW}.crt" \
        -subj "/C=CZ/O=Homelab/CN=${SERVER_FQDN}" \
        -addext "subjectAltName=DNS:${SERVER_FQDN},IP:${SERVER_IP}"
    chmod 600 "/etc/ssl/homelab/${HOSTNAME_NEW}.key"
fi

cat > /etc/nginx/sites-available/homelab <<EOF
server {
    listen 80;
    server_name ${SERVER_FQDN} ${SERVER_IP};
    return 301 https://\$host\$request_uri;
}

server {
    listen 443 ssl http2;
    server_name ${SERVER_FQDN} ${SERVER_IP};

    ssl_certificate     /etc/ssl/homelab/${HOSTNAME_NEW}.crt;
    ssl_certificate_key /etc/ssl/homelab/${HOSTNAME_NEW}.key;
    ssl_protocols       TLSv1.2 TLSv1.3;

    server_tokens off;
    add_header X-Content-Type-Options nosniff always;
    add_header X-Frame-Options DENY always;
    add_header Referrer-Policy no-referrer always;

    root /var/www/homelab;
    index index.html;

    location / {
        try_files \$uri \$uri/ =404;
    }
}
EOF
ln -sf /etc/nginx/sites-available/homelab /etc/nginx/sites-enabled/homelab
rm -f /etc/nginx/sites-enabled/default
nginx -t
systemctl enable --now nginx
systemctl reload nginx

# --- 7. automatic security updates ----------------------------------------
step "Unattended upgrades"
cat > /etc/apt/apt.conf.d/20auto-upgrades <<'EOF'
APT::Periodic::Update-Package-Lists "1";
APT::Periodic::Unattended-Upgrade "1";
EOF
systemctl enable --now unattended-upgrades

# --- 8. backup + systemd timer --------------------------------------------
step "Backup script and systemd timer"
cat > /usr/local/bin/backup-homelab.sh <<'EOF'
#!/usr/bin/env bash
set -euo pipefail

BACKUP_DIR="/var/backups/homelab"
SOURCES=(/etc /var/www/homelab)
KEEP_DAYS=7
STAMP="$(date +%F_%H%M)"
ARCHIVE="${BACKUP_DIR}/backup_${STAMP}.tar.gz"

mkdir -p "$BACKUP_DIR"
chmod 700 "$BACKUP_DIR"

tar -czf "$ARCHIVE" "${SOURCES[@]}"
chmod 600 "$ARCHIVE"

find "$BACKUP_DIR" -name 'backup_*.tar.gz' -mtime +"$KEEP_DAYS" -delete

logger -t backup-homelab "Zaloha OK: $ARCHIVE"
EOF
chmod 750 /usr/local/bin/backup-homelab.sh

cat > /etc/systemd/system/backup-homelab.service <<'EOF'
[Unit]
Description=Zaloha konfigurace a webu

[Service]
Type=oneshot
ExecStart=/usr/local/bin/backup-homelab.sh
EOF

cat > /etc/systemd/system/backup-homelab.timer <<'EOF'
[Unit]
Description=Denni zaloha v 02:30

[Timer]
OnCalendar=*-*-* 02:30:00
Persistent=true

[Install]
WantedBy=timers.target
EOF

systemctl daemon-reload
systemctl enable --now backup-homelab.timer
systemctl start backup-homelab.service

# --- 9. journal size -------------------------------------------------------
step "Limit systemd journal size"
mkdir -p /etc/systemd/journald.conf.d
cat > /etc/systemd/journald.conf.d/size.conf <<'EOF'
[Journal]
SystemMaxUse=200M
EOF
systemctl restart systemd-journald

echo
echo "Done. Verify with:  sudo ./verify-linux-server.sh"
