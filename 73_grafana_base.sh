#!/usr/bin/env bash
set -euo pipefail
source ./90_lib.sh; load_env

# --- helper: écrit seulement si différent ---
write_if_changed() { # usage: write_if_changed <dest> <<'EOF' ... EOF
  local dest="$1"; shift
  local tmp; tmp="$(mktemp)"
  cat > "$tmp"
  if [[ ! -f "$dest" ]] || ! cmp -s "$tmp" "$dest"; then
    install -D -m 0644 "$tmp" "$dest"
    echo "updated:$dest"
  else
    echo "unchanged:$dest"
  fi
  rm -f "$tmp"
}

changed_any=0
mark_changed(){ changed_any=1; }

[[ "${MON_ENABLE}" == "true" ]] || { info "Grafana disabled; skipping"; exit 0; }

log "Grafana: repo + install"
ensure_pkg software-properties-common wget gpg curl nginx
wget -q -O - https://packages.grafana.com/gpg.key | gpg --dearmor -o /usr/share/keyrings/grafana.gpg || true
echo "deb [signed-by=/usr/share/keyrings/grafana.gpg] https://packages.grafana.com/oss/deb stable main" > /etc/apt/sources.list.d/grafana.list
apt-get update -y && DEBIAN_FRONTEND=noninteractive apt-get install -y grafana prometheus prometheus-node-exporter
systemctl enable --now grafana-server prometheus prometheus-node-exporter

ensure_snap_certbot_cf

log "Grafana: cert (skip renewal logic pour l’instant)"
issue_cert "${MON_DOMAIN}" "${MON_PROPAGATION_SECONDS:-${CF_PROPAGATION_SECONDS:-30}}"

log "Nginx: vhost"
D='$'
write_if_changed "/etc/nginx/sites-available/${MON_DOMAIN}.conf" <<NGX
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
nginx_enable_site "${MON_DOMAIN}"

if [[ "${MON_AUTH_ENABLE}" == "true" ]]; then
  HTPASS=/etc/nginx/.htpasswd-grafana
  build_htpasswd "${MON_AUTH_USERS}" "$HTPASS"
  realm="${MON_AUTH_REALM_TEMPLATE//%HOSTNAME%/${MON_DOMAIN}}"
  # inject auth directives s'ils n'existent pas
  if ! grep -q 'auth_basic_user_file /etc/nginx/.htpasswd-grafana' "/etc/nginx/sites-available/${MON_DOMAIN}.conf"; then
    sed -i "/server_name ${MON_DOMAIN};/a \ \ \ \ auth_basic \"${realm}\";\n    auth_basic_user_file ${HTPASS};" "/etc/nginx/sites-available/${MON_DOMAIN}.conf"
    mark_changed
  fi
fi

# Reload Nginx si le vhost a bougé
nginx -t && systemctl reload nginx || true

############################################
# node_exporter collectors utiles
############################################
log "node_exporter: collectors"
if grep -q '^ARGS=' /etc/default/prometheus-node-exporter 2>/dev/null; then
  if ! grep -q -- '--collector.systemd' /etc/default/prometheus-node-exporter || ! grep -q -- '--collector.netstat' /etc/default/prometheus-node-exporter; then
    sed -i 's/^ARGS=.*/ARGS="--collector.systemd --collector.netstat"/' /etc/default/prometheus-node-exporter
    mark_changed
  fi
else
  echo 'ARGS="--collector.systemd --collector.netstat"' > /etc/default/prometheus-node-exporter
  mark_changed
fi

getent group systemd-journal >/dev/null || groupadd -r systemd-journal || true
usermod -aG systemd-journal prometheus || true
usermod -aG systemd-journal node_exporter || true

############################################
# Prometheus: config (crée si minimal manquant)
############################################
log "Prometheus: config minimale (création si besoin)"
if ! grep -q 'job_name:.*node' /etc/prometheus/prometheus.yml 2>/dev/null; then
  write_if_changed /etc/prometheus/prometheus.yml <<'YAML'
global:
  scrape_interval: 15s
  evaluation_interval: 15s

scrape_configs:
  - job_name: 'prometheus'
    static_configs:
      - targets: ['127.0.0.1:9090']

  - job_name: 'node'
    static_configs:
      - targets: ['127.0.0.1:9100']
YAML
  mark_changed
else
  info "Prometheus config already present; keeping as-is"
fi

############################################
# Grafana: datasource Prometheus
############################################
log "Grafana: datasource"
mkdir -p /etc/grafana/provisioning/datasources
write_if_changed /etc/grafana/provisioning/datasources/prometheus.yml <<'YAML'
apiVersion: 1
deleteDatasources:
  - name: Prometheus
    orgId: 1
datasources:
  - name: Prometheus
    type: prometheus
    access: proxy
    orgId: 1
    url: http://127.0.0.1:9090
    isDefault: true
    editable: false
YAML

# Redémarrages conditionnels
systemctl daemon-reload
if [[ $changed_any -eq 1 ]]; then
  systemctl try-restart prometheus-node-exporter prometheus grafana-server || true
fi

log "Grafana: report"
report_cert "${MON_DOMAIN}" || true
info "HTTP: $(curl_head https://${MON_DOMAIN}/login)"
