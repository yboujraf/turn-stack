#!/usr/bin/env bash
set -euo pipefail
# Reload nginx and try to restart coturn
systemctl reload nginx || true

# Sync coturn readable copies (if TURN_DOMAIN is set)
if grep -q '^TURN_DOMAIN=' ./.env 2>/dev/null; then
  set -a; source ./.env; set +a
  if id turnserver >/dev/null 2>&1 && [[ -n "${TURN_DOMAIN:-}" ]] && [[ -d "/etc/letsencrypt/live/${TURN_DOMAIN}" ]]; then
    install -d -m 750 -o turnserver -g turnserver /etc/coturn/certs
    install -m 640 -o turnserver -g turnserver \
      "/etc/letsencrypt/live/${TURN_DOMAIN}/fullchain.pem" /etc/coturn/certs/fullchain.pem
    install -m 640 -o turnserver -g turnserver \
      "/etc/letsencrypt/live/${TURN_DOMAIN}/privkey.pem"  /etc/coturn/certs/privkey.pem
  fi
fi

systemctl try-restart coturn || true
