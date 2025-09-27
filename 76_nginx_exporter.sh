#!/usr/bin/env bash
set -euo pipefail
source ./90_lib.sh 2>/dev/null || true
log(){ echo "[+] $*"; } ; info(){ echo "[*] $*"; } ; warn(){ echo "[!] $*" >&2; }

# helper: écrit seulement si le contenu change
write_if_changed() {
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

log "NGINX exporter: install/config"

# 0) prérequis
DEBIAN_FRONTEND=noninteractive apt-get update -y
DEBIAN_FRONTEND=noninteractive apt-get install -y curl jq tar  >/dev/null

# 1) Installer via APT si possible (Ubuntu 24.04: paquet 'nginx-prometheus-exporter')
if ! command -v nginx-prometheus-exporter >/dev/null 2>&1; then
  if apt-cache policy nginx-prometheus-exporter | grep -q 'Candidate:'; then
    DEBIAN_FRONTEND=noninteractive apt-get install -y nginx-prometheus-exporter
  elif apt-cache policy prometheus-nginx-exporter | grep -q 'Candidate:'; then
    # certaines distros portent ce nom
    DEBIAN_FRONTEND=noninteractive apt-get install -y prometheus-nginx-exporter
    ln -sf /usr/bin/prometheus-nginx-exporter /usr/local/bin/nginx-prometheus-exporter || true
  else
    # 2) Fallback GitHub (binaire officiel nginxinc, latest, linux_amd64)
    log "APT package not found; fetching latest from GitHub (nginxinc/nginx-prometheus-exporter)"
    ver="$(curl -fsSL https://api.github.com/repos/nginxinc/nginx-prometheus-exporter/releases/latest | jq -r .tag_name)"
    url="$(curl -fsSL https://api.github.com/repos/nginxinc/nginx-prometheus-exporter/releases/latest | \
           jq -r '.assets[] | select(.name|test("linux_amd64\\.tar\\.gz$")) | .browser_download_url' | head -n1)"
    [[ -n "$url" ]] || { warn "No linux_amd64 asset found"; exit 1; }
    tmpdir="$(mktemp -d)"
    curl -fsSL "$url" -o "$tmpdir/exporter.tgz"
    tar -xzf "$tmpdir/exporter.tgz" -C "$tmpdir"
    # cherche le binaire extrait
    bin_path="$(find "$tmpdir" -type f -name 'nginx-prometheus-exporter' | head -n1)"
    install -D -m 0755 "$bin_path" /usr/local/bin/nginx-prometheus-exporter
    rm -rf "$tmpdir"
  fi
fi

# 3) Service systemd
# Si le paquet a déjà installé un service, on préfère un override; sinon on crée notre service.
unit="/etc/systemd/system/nginx-prometheus-exporter.service"
if systemctl list-unit-files | grep -q '^nginx-prometheus-exporter.service'; then
  # override pour forcer les arguments (Ubuntu lit aussi /etc/default/nginx-prometheus-exporter; on couvre les deux)
  mkdir -p /etc/systemd/system/nginx-prometheus-exporter.service.d
  write_if_changed /etc/systemd/system/nginx-prometheus-exporter.service.d/override.conf <<'OVR'
[Service]
Environment="ARGS=-web.listen-address=127.0.0.1:9113 -web.telemetry-path=/metrics -nginx.scrape-uri=http://127.0.0.1:8080/stub_status"
ExecStart=
ExecStart=/usr/bin/nginx-prometheus-exporter $ARGS
OVR
  # fichier /etc/default si le paquet l'utilise
  write_if_changed /etc/default/nginx-prometheus-exporter <<'DEF'
ARGS="-web.listen-address=127.0.0.1:9113 -web.telemetry-path=/metrics -nginx.scrape-uri=http://127.0.0.1:8080/stub_status"
DEF
else
  # service complet si absent
  write_if_changed "$unit" <<'UNIT'
[Unit]
Description=NGINX Prometheus Exporter
After=network.target nginx.service
Requires=nginx.service

[Service]
User=www-data
Group=www-data
Environment="ARGS=-web.listen-address=127.0.0.1:9113 -web.telemetry-path=/metrics -nginx.scrape-uri=http://127.0.0.1:8080/stub_status"
ExecStart=/usr/local/bin/nginx-prometheus-exporter $ARGS
Restart=always
RestartSec=5
NoNewPrivileges=true

[Install]
WantedBy=multi-user.target
UNIT
fi

systemctl daemon-reload
systemctl enable --now nginx-prometheus-exporter

# 4) Prometheus: ajouter le job 'nginx' si absent
if ! grep -qE "job_name: *'?nginx'?" /etc/prometheus/prometheus.yml 2>/dev/null; then
  info "Prometheus: append nginx job"
  {
    echo ""
    echo "  - job_name: 'nginx'"
    echo "    static_configs:"
    echo "      - targets: ['127.0.0.1:9113']"
  } >> /etc/prometheus/prometheus.yml
  systemctl reload prometheus || systemctl restart prometheus || warn "Prometheus reload failed"
else
  info "Prometheus: nginx job already present; skipping"
fi

# 5) Sanity checks
curl -fsS http://127.0.0.1:8080/stub_status | sed -n '1,3p' || warn "stub_status not reachable"
curl -fsS http://127.0.0.1:9113/metrics | head -n 5 || warn "Exporter not responding on 127.0.0.1:9113"

info "NGINX exporter ready (scrape: 127.0.0.1:9113)"
