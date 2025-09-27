#!/usr/bin/env bash
set -euo pipefail

# --- helper local ---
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

APP="vps-basics"
BASE_DIR="/var/lib/grafana/dashboards/${APP}"
PROV="/etc/grafana/provisioning/dashboards/${APP}.yml"

mkdir -p "${BASE_DIR}"

write_if_changed "${BASE_DIR}/dashboard.json" <<'JSON'
{
  "uid": "vps-basics",
  "title": "VPS – Basics",
  "schemaVersion": 39,
  "version": 1,
  "time": { "from": "now-6h", "to": "now" },
  "refresh": "30s",
  "templating": {
    "list": [
      { "name": "service", "type": "constant", "query": "nginx.service",
        "current": { "text": "nginx.service", "value": "nginx.service" } }
    ]
  },
  "panels": [
    { "type": "stat", "title": "CPU utilisé (%)", "gridPos": {"h":6,"w":6,"x":0,"y":0},
      "targets":[{"expr":"100 - (avg(rate(node_cpu_seconds_total{mode=\"idle\"}[5m])) * 100)"}],
      "fieldConfig":{"defaults":{"unit":"percent","decimals":1}} },
    { "type": "stat", "title": "RAM utilisée (%)", "gridPos": {"h":6,"w":6,"x":6,"y":0},
      "targets":[{"expr":"(1 - (node_memory_MemAvailable_bytes / node_memory_MemTotal_bytes)) * 100"}],
      "fieldConfig":{"defaults":{"unit":"percent","decimals":1}} },
    { "type": "stat", "title": "Connexions TCP établies", "gridPos": {"h":6,"w":6,"x":12,"y":0},
      "targets":[{"expr":"node_netstat_Tcp_CurrEstab"}] },
    { "type": "stat", "title": "Statut service ($service)", "gridPos": {"h":6,"w":6,"x":18,"y":0},
      "targets":[{"expr":"max by(name) (node_systemd_unit_state{name=\"$service\",state=\"active\"})"}],
      "fieldConfig":{"defaults":{"mappings":[{"type":"value","options":{"0":{"text":"INACTIF"},"1":{"text":"ACTIF"}}}]}} },
    { "type": "timeseries", "title": "Réseau RX/TX (bytes/s)", "gridPos": {"h":9,"w":12,"x":0,"y":6},
      "targets":[
        {"expr":"sum by(device) (rate(node_network_receive_bytes_total{device!=\"lo\"}[5m]))","legendFormat":"RX {{device}}"},
        {"expr":"sum by(device) (rate(node_network_transmit_bytes_total{device!=\"lo\"}[5m]))","legendFormat":"TX {{device}}"}
      ],
      "fieldConfig":{"defaults":{"unit":"Bps"}} },
    { "type": "stat", "title": "Disque utilisé (%) – /", "gridPos": {"h":9,"w":6,"x":12,"y":6},
      "targets":[{"expr":"100 * (1 - (node_filesystem_free_bytes{mountpoint=\"/\",fstype!~\"tmpfs|autofs|overlay\"} / node_filesystem_size_bytes{mountpoint=\"/\",fstype!~\"tmpfs|autofs|overlay\"}))"}],
      "fieldConfig":{"defaults":{"unit":"percent","decimals":1}} },
    { "type": "table", "title": "OS / Kernel", "gridPos": {"h":9,"w":6,"x":18,"y":6},
      "targets":[{"expr":"node_uname_info"}],
      "transformations":[
        {"id":"labelsToFields","options":{"mode":"columns"}},
        {"id":"filterFieldsByName","options":{"include":{"names":["machine","release","sysname","version"]}}}
      ] }
  ]
}
JSON

chown -R grafana:grafana "${BASE_DIR}"

write_if_changed "${PROV}" <<YAML
apiVersion: 1
providers:
  - name: '${APP}'
    orgId: 1
    folder: 'VPS – Basics'
    type: file
    options:
      path: ${BASE_DIR}
      recursive: false
      allowUiUpdates: true
YAML
