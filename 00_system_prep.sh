#!/usr/bin/env bash
set -euo pipefail
source ./90_lib.sh; load_env

log "System prep"
hostnamectl set-hostname "${SYS_HOSTNAME}" || true
[[ -n "${SYS_TIMEZONE:-}" ]] && timedatectl set-timezone "${SYS_TIMEZONE}" || true

ensure_pkg curl git ufw fail2ban unattended-upgrades jq apache2-utils gnupg2 ca-certificates lsb-release dnsutils
systemctl enable --now unattended-upgrades || true

ufw --force reset || true
ufw default deny incoming
ufw default allow outgoing
ufw allow 22/tcp; ufw allow 80/tcp; ufw allow 443/tcp
ufw --force enable

systemctl enable --now fail2ban || true
