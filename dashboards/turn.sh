#!/usr/bin/env bash
set -euo pipefail

# --- helper: write only if content changed (idempotent) ---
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

APP="turn"
BASE_DIR="/var/lib/grafana/dashboards/${APP}"
PROV="/etc/grafana/provisioning/dashboards/${APP}.yml"

mkdir -p "${BASE_DIR}"

# Dashboard JSON: TURN (coturn) with Prometheus 'turn' job
write_if_changed "${BASE_DIR}/dashboard.json" <<'JSON'
{
  "uid": "turn-metrics",
  "title": "TURN (coturn) — Metrics",
  "schemaVersion": 39,
  "version": 1,
  "refresh": "30s",
  "time": { "from": "now-24h", "to": "now" },
  "tags": ["turn","coturn","prometheus"],
  "templating": {
    "list": [
      {
        "name": "job",
        "type": "query",
        "datasource": "Prometheus",
        "query": "label_values(up, job)",
        "refresh": 2,
        "current": { "text": "turn", "value": "turn", "selected": true },
        "includeAll": false
      },
      {
        "name": "instance",
        "type": "query",
        "datasource": "Prometheus",
        "query": "label_values(up{job=\"$job\"}, instance)",
        "refresh": 2
      }
    ]
  },
  "panels": [
    {
      "type": "stat",
      "title": "Exporter UP",
      "id": 1,
      "gridPos": { "h": 4, "w": 4, "x": 0, "y": 0 },
      "datasource": "Prometheus",
      "targets": [
        { "expr": "max(up{job=\"$job\",instance=~\"$instance\"})" }
      ],
      "fieldConfig": {
        "defaults": {
          "unit": "none",
          "thresholds": {
            "mode": "absolute",
            "steps": [
              { "color": "red", "value": 0 },
              { "color": "green", "value": 1 }
            ]
          }
        }
      }
    },
    {
      "type": "stat",
      "title": "Throughput In (B/s)",
      "id": 2,
      "gridPos": { "h": 4, "w": 5, "x": 4, "y": 0 },
      "datasource": "Prometheus",
      "targets": [
        { "expr": "sum without(realm) (rate(turn_total_traffic_rcvb{job=\"$job\",instance=~\"$instance\"}[5m]))" }
      ],
      "fieldConfig": { "defaults": { "unit": "Bps", "decimals": 2 } }
    },
    {
      "type": "stat",
      "title": "Throughput Out (B/s)",
      "id": 3,
      "gridPos": { "h": 4, "w": 5, "x": 9, "y": 0 },
      "datasource": "Prometheus",
      "targets": [
        { "expr": "sum without(realm) (rate(turn_total_traffic_sentb{job=\"$job\",instance=~\"$instance\"}[5m]))" }
      ],
      "fieldConfig": { "defaults": { "unit": "Bps", "decimals": 2 } }
    },
    {
      "type": "stat",
      "title": "Finished sessions In (B/s)",
      "id": 4,
      "gridPos": { "h": 4, "w": 5, "x": 14, "y": 0 },
      "datasource": "Prometheus",
      "targets": [
        { "expr": "sum without(realm) (rate(turn_traffic_rcvb{job=\"$job\",instance=~\"$instance\"}[5m]))" }
      ],
      "fieldConfig": { "defaults": { "unit": "Bps", "decimals": 2 } }
    },
    {
      "type": "stat",
      "title": "Finished sessions Out (B/s)",
      "id": 5,
      "gridPos": { "h": 4, "w": 5, "x": 19, "y": 0 },
      "datasource": "Prometheus",
      "targets": [
        { "expr": "sum without(realm) (rate(turn_traffic_sentb{job=\"$job\",instance=~\"$instance\"}[5m]))" }
      ],
      "fieldConfig": { "defaults": { "unit": "Bps", "decimals": 2 } }
    },

    {
      "type": "timeseries",
      "title": "Total Throughput (B/s)",
      "id": 10,
      "gridPos": { "h": 8, "w": 12, "x": 0, "y": 4 },
      "datasource": "Prometheus",
      "targets": [
        { "expr": "sum without(realm) (rate(turn_total_traffic_rcvb{job=\"$job\",instance=~\"$instance\"}[5m]))", "legendFormat": "RX total" },
        { "expr": "sum without(realm) (rate(turn_total_traffic_sentb{job=\"$job\",instance=~\"$instance\"}[5m]))", "legendFormat": "TX total" }
      ],
      "fieldConfig": { "defaults": { "unit": "Bps" } }
    },
    {
      "type": "timeseries",
      "title": "Finished Sessions Throughput (B/s)",
      "id": 11,
      "gridPos": { "h": 8, "w": 12, "x": 12, "y": 4 },
      "datasource": "Prometheus",
      "targets": [
        { "expr": "sum without(realm) (rate(turn_traffic_rcvb{job=\"$job\",instance=~\"$instance\"}[5m]))", "legendFormat": "RX finished" },
        { "expr": "sum without(realm) (rate(turn_traffic_sentb{job=\"$job\",instance=~\"$instance\"}[5m]))", "legendFormat": "TX finished" }
      ],
      "fieldConfig": { "defaults": { "unit": "Bps" } }
    },

    {
      "type": "timeseries",
      "title": "Scrape health (duration, samples)",
      "id": 20,
      "gridPos": { "h": 8, "w": 12, "x": 0, "y": 12 },
      "datasource": "Prometheus",
      "targets": [
        { "expr": "scrape_duration_seconds{job=\"$job\",instance=~\"$instance\"}", "legendFormat": "scrape_duration_seconds" },
        { "expr": "scrape_samples_post_metric_relabeling{job=\"$job\",instance=~\"$instance\"}", "legendFormat": "scrape_samples_post_metric_relabeling" }
      ]
    },
    {
      "type": "stat",
      "title": "Scrape status (UP)",
      "id": 21,
      "gridPos": { "h": 4, "w": 4, "x": 12, "y": 12 },
      "datasource": "Prometheus",
      "targets": [
        { "expr": "max(up{job=\"$job\",instance=~\"$instance\"})" }
      ],
      "fieldConfig": {
        "defaults": {
          "unit": "none",
          "thresholds": {
            "mode": "absolute",
            "steps": [
              { "color": "red", "value": 0 },
              { "color": "green", "value": 1 }
            ]
          }
        }
      }
    },
    {
      "type": "table",
      "title": "Labels (debug)",
      "id": 22,
      "gridPos": { "h": 8, "w": 8, "x": 16, "y": 12 },
      "datasource": "Prometheus",
      "targets": [
        { "expr": "topk(1, up{job=\"$job\",instance=~\"$instance\"})" }
      ],
      "transformations": [
        { "id": "labelsToFields", "options": { "mode": "columns" } }
      ]
    }
  ]
}
JSON

chown -R grafana:grafana "${BASE_DIR}"

# Provider: dedicated folder in Grafana
write_if_changed "${PROV}" <<YAML
apiVersion: 1
providers:
  - name: '${APP}'
    orgId: 1
    folder: 'TURN'
    type: file
    options:
      path: ${BASE_DIR}
      recursive: false
      allowUiUpdates: true
YAML
