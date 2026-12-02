#!/usr/bin/env bash
# Install to: /usr/local/bin/backup-homelab.sh (chmod 750)
# Daily backup of /etc and the web root, keeps the last KEEP_DAYS days.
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

# delete backups older than KEEP_DAYS days
find "$BACKUP_DIR" -name 'backup_*.tar.gz' -mtime +"$KEEP_DAYS" -delete

logger -t backup-homelab "Zaloha OK: $ARCHIVE"
