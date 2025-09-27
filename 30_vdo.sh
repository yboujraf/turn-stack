#!/usr/bin/env bash
set -euo pipefail
source ./90_lib.sh; load_env

[[ "${VDO_ENABLE}" == "true" ]] || { info "VDO disabled; skipping"; exit 0; }

log "VDO: deps"
ensure_nginx_base
ensure_snap_certbot_cf

log "VDO: cert"
issue_cert "${VDO_DOMAIN}" "${VDO_PROPAGATION_SECONDS:-${CF_PROPAGATION_SECONDS:-30}}"

log "VDO: webroot"
WEBROOT=/var/www/vdo.ninja
mkdir -p "$WEBROOT"
if [[ ! -d "$WEBROOT/.git" ]]; then
  git clone https://github.com/steveseguin/vdo.ninja "$WEBROOT" || true
else
  (cd "$WEBROOT" && git pull --ff-only) || true
fi

REWRITE_SNIPPET=/etc/nginx/snippets/vdo_ninja_nobranding.conf
if [[ "${VDO_NOBRANDING}" == "true" ]]; then
  mkdir -p /etc/nginx/snippets
  cat > "$REWRITE_SNIPPET" <<'R'
# Optional: auto-append ?nobranding when no query
location = / { if ($is_args = "") { return 302 /index.html?nobranding; } }
location = /index.html { if ($is_args = "") { return 302 /index.html?nobranding; } }
R
fi

log "VDO: nginx vhost"
D='$'
cat > "/etc/nginx/sites-available/${VDO_DOMAIN}.conf" <<NGX
server {
    listen 80;
    listen [::]:80;
    server_name ${VDO_DOMAIN};
    return 301 https://${D}host${D}request_uri;
}

server {
    listen 443 ssl http2;
    listen [::]:443 ssl http2;
    server_name ${VDO_DOMAIN};

    ssl_certificate     /etc/letsencrypt/live/${VDO_DOMAIN}/fullchain.pem;
    ssl_certificate_key /etc/letsencrypt/live/${VDO_DOMAIN}/privkey.pem;

    root /var/www/vdo.ninja;
    index index.html;

    add_header X-Content-Type-Options nosniff always;
    add_header X-Frame-Options SAMEORIGIN always;
    add_header Referrer-Policy no-referrer-when-downgrade always;
}
NGX

# Inject optional Basic Auth
if [[ "${VDO_AUTH_ENABLE}" == "true" ]]; then
  HTPASS=/etc/nginx/.htpasswd-vdo
  build_htpasswd "${VDO_AUTH_USERS}" "$HTPASS"
  realm="${VDO_AUTH_REALM_TEMPLATE//%HOSTNAME%/${VDO_DOMAIN}}"
  sed -i "/server_name ${VDO_DOMAIN};/a \
    auth_basic \"${realm}\";\n    auth_basic_user_file ${HTPASS};\n" "/etc/nginx/sites-available/${VDO_DOMAIN}.conf"
fi

# Inject rewrite include only if file exists
if [[ -f "$REWRITE_SNIPPET" ]]; then
  sed -i "/index index.html;/a \
    include ${REWRITE_SNIPPET};\n" "/etc/nginx/sites-available/${VDO_DOMAIN}.conf"
fi

nginx_enable_site "${VDO_DOMAIN}"

log "VDO: report"
report_cert "${VDO_DOMAIN}" || true
info "HTTP: $(curl_head https://${VDO_DOMAIN})"
