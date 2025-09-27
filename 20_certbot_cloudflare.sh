#!/usr/bin/env bash
set -euo pipefail
source ./90_lib.sh; load_env

log "Install Certbot + CF plugin + token"
ensure_snap_certbot_cf
