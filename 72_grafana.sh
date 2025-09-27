#!/usr/bin/env bash
set -euo pipefail
source ./90_lib.sh; load_env

[[ "${MON_ENABLE}" == "true" ]] || { info "Grafana disabled; skipping"; exit 0; }

log "Grafana: install"
ensure_pkg software-properties-common wget gpg
wget -q -O - https://packages.grafana.com/gpg.key | gpg --dearmor -o /usr/share/keyrings/grafana.gpg || true
echo "deb [signed-by=/usr/share/keyrings/grafana.gpg] https://packages.grafana.com/oss/deb stable main" > /etc/apt/sources.list.d/grafana.list
apt-get update -y && DEBIAN_FRONTEND=noninteractive apt-get install -y grafana
systemctl enable --now grafana-server

ensure_snap_certbot_cf

log "Grafana: cert"
issue_cert "${MON_DOMAIN}" "${MON_PROPAGATION_SECONDS:-${CF_PROPAGATION_SECONDS:-30}}"

log "Grafana: nginx vhost"
D='$'
cat > "/etc/nginx/sites-available/${MON_DOMAIN}.conf" <<NGX
server {
    listen 80; listen [::]:80;
    server_name ${MON_DOMAIN};
    return 301 https://${D}host${D}request_uri;
}
server {
    listen 443 ssl http2; listen [::]:443 ssl http2;
    server_name ${MON_DOMAIN};
    ssl_certificate     /etc/letsencrypt/live/${MON_DOMAIN}/fullchain.pem;
    ssl_certificate_key /etc/letsencrypt/live/${MON_DOMAIN}/privkey.pem;
    location / {
        proxy_pass http://127.0.0.1:3000/;
        proxy_set_header Host ${D}host;
        proxy_set_header X-Forwarded-For ${D}proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto ${D}scheme;
    }
}
NGX

if [[ "${MON_AUTH_ENABLE}" == "true" ]]; then
  HTPASS=/etc/nginx/.htpasswd-grafana
  build_htpasswd "${MON_AUTH_USERS}" "$HTPASS"
  realm="${MON_AUTH_REALM_TEMPLATE//%HOSTNAME%/${MON_DOMAIN}}"
  sed -i "/server_name ${MON_DOMAIN};/a \
    auth_basic \"${realm}\";\n    auth_basic_user_file ${HTPASS};\n" "/etc/nginx/sites-available/${MON_DOMAIN}.conf"
fi

nginx_enable_site "${MON_DOMAIN}"

log "Grafana: report"
report_cert "${MON_DOMAIN}" || true
info "HTTP: $(curl_head https://${MON_DOMAIN}/login)"
