#!/usr/bin/env bash
set -euo pipefail
source ./90_lib.sh; load_env

log "Install Nginx (safe)"
ensure_nginx_base
