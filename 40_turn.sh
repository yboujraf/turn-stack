#!/usr/bin/env bash
set -euo pipefail
source ./90_lib.sh; load_env

[[ "${TURN_ENABLE}" == "true" ]] || { info "TURN disabled; skipping"; exit 0; }

log "TURN: deps"
ensure_pkg coturn
ensure_snap_certbot_cf

log "TURN: cert"
issue_cert "${TURN_DOMAIN}" "${TURN_PROPAGATION_SECONDS:-${CF_PROPAGATION_SECONDS:-30}}"

# Coturn-readable copies of LE certs
install -d -m 750 -o turnserver -g turnserver /etc/coturn/certs
install -m 640 -o turnserver -g turnserver "/etc/letsencrypt/live/${TURN_DOMAIN}/fullchain.pem" /etc/coturn/certs/fullchain.pem
install -m 640 -o turnserver -g turnserver "/etc/letsencrypt/live/${TURN_DOMAIN}/privkey.pem"  /etc/coturn/certs/privkey.pem

log "TURN: config"
cat > /etc/turnserver.conf <<CFG
listening-port=3478
tls-listening-port=5349
realm=${TURN_REALM}
user=${TURN_USER}:${TURN_PASS}
cert=/etc/coturn/certs/fullchain.pem
pkey=/etc/coturn/certs/privkey.pem
min-port=${TURN_MIN_PORT}
max-port=${TURN_MAX_PORT}
no-sslv2
no-sslv3
no-tlsv1
fingerprint
lt-cred-mech
verbose
CFG

# Enable & open firewall
sed -i 's/^#\?TURNSERVER_ENABLED=.*/TURNSERVER_ENABLED=1/' /etc/default/coturn || true
ufw allow 3478,5349/tcp || true
ufw allow 3478,5349/udp || true
ufw allow ${TURN_MIN_PORT}:${TURN_MAX_PORT}/udp || true

systemctl enable --now coturn
systemctl restart coturn

log "TURN: report"
systemctl status coturn --no-pager --lines=0 || true
ss -luntp | awk 'NR==1 || /:3478|:5349/' || true
info "TLS: $(echo | openssl s_client -connect ${TURN_DOMAIN}:5349 -servername ${TURN_DOMAIN} 2>/dev/null | openssl x509 -noout -subject -issuer -enddate || true)"
