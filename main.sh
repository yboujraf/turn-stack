#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
source ./90_lib.sh; load_env

log "System prep"; ./00_system_prep.sh
log "Install Nginx"; ./10_nginx_install.sh
log "Install Certbot + Cloudflare"; ./20_certbot_cloudflare.sh

[[ "${VDO_ENABLE}" == "true" ]] && { log "Deploy VDO"; ./30_vdo.sh; } || info "VDO disabled"
[[ "${TURN_ENABLE}" == "true" ]] && { log "Deploy TURN"; ./40_turn.sh; } || info "TURN disabled"
[[ "${BBOX_ENABLE}" == "true" ]] && { log "Deploy BBox"; ./65_bbox.sh; } || info "BBox disabled"
[[ "${MON_ENABLE}" == "true" ]] && { log "Deploy Grafana"; ./72_grafana.sh; } || info "Grafana disabled"

log "Done"; ./80_status.sh || true
