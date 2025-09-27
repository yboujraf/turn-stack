#!/usr/bin/env bash
set -euo pipefail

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

APP="nginx"
BASE_DIR="/var/lib/grafana/dashboards/${APP}"
PROV="/etc/grafana/provisioning/dashboards/${APP}.yml"

mkdir -p "${BASE_DIR}"

# Dashboard basé sur metrics stub_status via nginx-prometheus-exporter
write_if_changed "${BASE_DIR}/dashboard.json" <<'JSON'
{
  "uid": "nginx-basic",
  "title": "NGINX – Basics",
  "schemaVersion": 39,
  "version": 1,
  "time": { "from": "now-6h", "to": "now" },
  "refresh": "30s",
  "tags": ["nginx","stub_status","exporter"],
  "templating": {
    "list": [
      {
        "name": "instance",
        "type": "query",
        "datasource": "Prometheus",
        "query": "label_values(up{job=\"nginx\"}, instance)",
        "refresh": 2,
        "current": { "selected": true, "text": "127.0.0.1:9113", "value": "127.0.0.1:9113" }
      }
    ]
  },
  "panels": [
    {
      "type": "stat",
      "title": "Exporter UP",
      "gridPos": { "h": 4, "w": 4, "x": 0, "y": 0 },
      "datasource": "Prometheus",
      "targets": [ { "expr": "up{job=\"nginx\",instance=~\"$instance\"}" } ],
      "fieldConfig": { "defaults": { "mappings": [ { "type": "value", "options": { "0": { "text": "DOWN" }, "1": { "text": "UP" } } } ] } }
    },
    {
      "type": "stat",
      "title": "Active connections",
      "gridPos": { "h": 4, "w": 4, "x": 4, "y": 0 },
      "datasource": "Prometheus",
      "targets": [ { "expr": "nginx_connections_active{instance=~\"$instance\"}" } ]
    },
    {
      "type": "stat",
      "title": "Req/s",
      "gridPos": { "h": 4, "w": 4, "x": 8, "y": 0 },
      "datasource": "Prometheus",
      "targets": [ { "expr": "rate(nginx_http_requests_total{instance=~\"$instance\"}[$__rate_interval])" } ],
      "fieldConfig": { "defaults": { "decimals": 2 } }
    },
    {
      "type": "timeseries",
      "title": "Connections states",
      "gridPos": { "h": 8, "w": 12, "x": 0, "y": 4 },
      "datasource": "Prometheus",
      "targets": [
        { "expr": "nginx_connections_reading{instance=~\"$instance\"}", "legendFormat": "reading" },
        { "expr": "nginx_connections_writing{instance=~\"$instance\"}", "legendFormat": "writing" },
        { "expr": "nginx_connections_waiting{instance=~\"$instance\"}", "legendFormat": "waiting" }
      ]
    },
    {
      "type": "timeseries",
      "title": "Requests per second",
      "gridPos": { "h": 8, "w": 12, "x": 12, "y": 4 },
      "datasource": "Prometheus",
      "targets": [
        { "expr": "rate(nginx_http_requests_total{instance=~\"$instance\"}[$__rate_interval])", "legendFormat": "req/s" }
      ]
    },
    {
      "type": "timeseries",
      "title": "Accepted vs Handled (per s)",
      "gridPos": { "h": 8, "w": 12, "x": 0, "y": 12 },
      "datasource": "Prometheus",
      "targets": [
        { "expr": "rate(nginx_connections_accepted{instance=~\"$instance\"}[$__rate_interval])", "legendFormat": "accepted/s" },
        { "expr": "rate(nginx_connections_handled{instance=~\"$instance\"}[$__rate_interval])", "legendFormat": "handled/s" }
      ]
    }
  ]
}
JSON

chown -R grafana:grafana "${BASE_DIR}"

write_if_changed "${PROV}" <<YAML
apiVersion: 1
providers:
  - name: '${APP}'
    orgId: 1
    folder: 'NGINX'
    type: file
    options:
      path: ${BASE_DIR}
      recursive: false
      allowUiUpdates: true
YAML
