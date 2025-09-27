#!/usr/bin/env bash
set -euo pipefail
source ./90_lib.sh; load_env

usage(){ echo "Usage: $0 --vdo|--turn|--bbox|--grafana|--all"; exit 1; }
[[ $# -ge 1 ]] || usage

ensure_snap_certbot_cf

renew(){ local name="$1"; certbot renew --cert-name "$name" || true; }

case "$1" in
  --vdo) renew "${VDO_DOMAIN}"; systemctl reload nginx || true ;;
  --turn) renew "${TURN_DOMAIN}"; systemctl restart coturn || true ;;
  --bbox) renew "${BBOX_DOMAIN}"; systemctl reload nginx || true ;;
  --grafana) renew "${MON_DOMAIN}"; systemctl reload nginx || true ;;
  --all) certbot renew || true; systemctl reload nginx || true; systemctl try-restart coturn || true ;;
  *) usage ;;
ESAC
