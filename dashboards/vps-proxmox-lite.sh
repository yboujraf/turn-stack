# dashboards/vps-proxmox-lite.sh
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

APP="vps-proxmox-lite"
BASE_DIR="/var/lib/grafana/dashboards/${APP}"
PROV="/etc/grafana/provisioning/dashboards/${APP}.yml"
mkdir -p "${BASE_DIR}"

write_if_changed "${BASE_DIR}/dashboard.json" <<'JSON'
{
  "uid": "vps-proxmox-lite",
  "title": "VPS – Proxmox-like (lite)",
  "schemaVersion": 39,
  "version": 2,
  "time": { "from": "now-24h", "to": "now" },
  "refresh": "30s",
  "tags": ["vps","proxmox-like","node_exporter"],
  "templating": {
    "list": [
      {
        "name": "job", "type": "query", "datasource": "Prometheus",
        "query": "label_values(up, job)", "refresh": 2,
        "current": {"text":"node","value":"node","selected":true}
      },
      {
        "name": "instance", "type": "query", "datasource": "Prometheus",
        "query": "label_values(up{job=\"$job\"}, instance)", "refresh": 2
      },
      {
        "name": "iface", "type": "query", "datasource": "Prometheus",
        "query": "label_values(node_network_receive_bytes_total{job=\"$job\",instance=~\"$instance\",device!=\"lo\"}, device)",
        "refresh": 2
      },
      {
        "name": "mount", "type": "query", "datasource": "Prometheus",
        "query": "label_values(node_filesystem_size_bytes{job=\"$job\",instance=~\"$instance\",fstype!~\"tmpfs|autofs|overlay\"}, mountpoint)",
        "refresh": 2, "current": {"text":"/","value":"/","selected":true}
      },
      {
        "name": "disk", "type": "query", "datasource": "Prometheus",
        "query": "label_values(node_disk_io_time_seconds_total{job=\"$job\",instance=~\"$instance\",device!~\"loop|ram|dm-\"}, device)",
        "refresh": 2
      }
    ]
  },
  "panels": [
    { "type":"stat","title":"Uptime","id":10,"gridPos":{"h":4,"w":4,"x":0,"y":0},"datasource":"Prometheus",
      "targets":[{"expr":"time() - node_boot_time_seconds{job=\"$job\",instance=~\"$instance\"}"}],
      "fieldConfig":{"defaults":{"unit":"s","decimals":0}} },

    { "type":"stat","title":"CPU usage (%)","id":11,"gridPos":{"h":4,"w":4,"x":4,"y":0},"datasource":"Prometheus",
      "targets":[{"expr":"100 - (avg without(cpu) (rate(node_cpu_seconds_total{job=\"$job\",instance=~\"$instance\",mode=\"idle\"}[$__rate_interval])) * 100)"}],
      "fieldConfig":{"defaults":{"unit":"percent","decimals":1}} },

    { "type":"stat","title":"IO delay (%)","id":12,"gridPos":{"h":4,"w":4,"x":8,"y":0},"datasource":"Prometheus",
      "targets":[{"expr":"(avg without(cpu) (rate(node_cpu_seconds_total{job=\"$job\",instance=~\"$instance\",mode=\"iowait\"}[$__rate_interval])) * 100)"}],
      "fieldConfig":{"defaults":{"unit":"percent","decimals":2}} },

    { "type":"stat","title":"Load avg (1m)","id":13,"gridPos":{"h":4,"w":4,"x":12,"y":0},"datasource":"Prometheus",
      "targets":[{"expr":"node_load1{job=\"$job\",instance=~\"$instance\"}"}],
      "fieldConfig":{"defaults":{"decimals":2}} },

    { "type":"stat","title":"RAM usage (%)","id":14,"gridPos":{"h":4,"w":4,"x":16,"y":0},"datasource":"Prometheus",
      "targets":[{"expr":"(1 - (node_memory_MemAvailable_bytes{job=\"$job\",instance=~\"$instance\"} / node_memory_MemTotal_bytes{job=\"$job\",instance=~\"$instance\"})) * 100"}],
      "fieldConfig":{"defaults":{"unit":"percent","decimals":1}} },

    { "type":"stat","title":"Disk used (%) – $mount","id":15,"gridPos":{"h":4,"w":4,"x":20,"y":0},"datasource":"Prometheus",
      "targets":[{"expr":"100 * (1 - (node_filesystem_free_bytes{job=\"$job\",instance=~\"$instance\",mountpoint=\"$mount\",fstype!~\"tmpfs|autofs|overlay\"} / node_filesystem_size_bytes{job=\"$job\",instance=~\"$instance\",mountpoint=\"$mount\",fstype!~\"tmpfs|autofs|overlay\"}))"}],
      "fieldConfig":{"defaults":{"unit":"percent","decimals":1,
        "thresholds":{"mode":"absolute","steps":[{"color":"green"},{"color":"orange","value":70},{"color":"red","value":90}]}}} },

    { "type":"timeseries","title":"CPU usage / IO delay (%)","id":21,"gridPos":{"h":8,"w":12,"x":0,"y":4},"datasource":"Prometheus",
      "targets":[
        {"expr":"100 - (avg without(cpu) (rate(node_cpu_seconds_total{job=\"$job\",instance=~\"$instance\",mode=\"idle\"}[$__rate_interval])) * 100)","legendFormat":"CPU %"},
        {"expr":"(avg without(cpu) (rate(node_cpu_seconds_total{job=\"$job\",instance=~\"$instance\",mode=\"iowait\"}[$__rate_interval])) * 100)","legendFormat":"IOwait %"}],
      "fieldConfig":{"defaults":{"unit":"percent"}} },

    { "type":"timeseries","title":"Server load (1/5/15)","id":22,"gridPos":{"h":8,"w":12,"x":12,"y":4},"datasource":"Prometheus",
      "targets":[
        {"expr":"node_load1{job=\"$job\",instance=~\"$instance\"}","legendFormat":"load1"},
        {"expr":"node_load5{job=\"$job\",instance=~\"$instance\"}","legendFormat":"load5"},
        {"expr":"node_load15{job=\"$job\",instance=~\"$instance\"}","legendFormat":"load15"}] },

    { "type":"timeseries","title":"Memory usage vs Total","id":23,"gridPos":{"h":8,"w":12,"x":0,"y":12},"datasource":"Prometheus",
      "targets":[
        {"expr":"node_memory_MemTotal_bytes{job=\"$job\",instance=~\"$instance\"}","legendFormat":"Total"},
        {"expr":"node_memory_MemTotal_bytes{job=\"$job\",instance=~\"$instance\"} - node_memory_MemAvailable_bytes{job=\"$job\",instance=~\"$instance\"}","legendFormat":"Used"}],
      "fieldConfig":{"defaults":{"unit":"bytes"}} },

    { "type":"timeseries","title":"Swap used","id":24,"gridPos":{"h":8,"w":12,"x":12,"y":12},"datasource":"Prometheus",
      "targets":[{"expr":"node_memory_SwapTotal_bytes{job=\"$job\",instance=~\"$instance\"} - node_memory_SwapFree_bytes{job=\"$job\",instance=~\"$instance\"}","legendFormat":"Swap used"}],
      "fieldConfig":{"defaults":{"unit":"bytes"}} },

    { "type":"timeseries","title":"Network traffic (bytes/s) – $iface","id":25,"gridPos":{"h":8,"w":12,"x":0,"y":20},"datasource":"Prometheus",
      "targets":[
        {"expr":"sum by(device) (rate(node_network_receive_bytes_total{job=\"$job\",instance=~\"$instance\",device=~\"$iface\",device!=\"lo\"}[$__rate_interval]))","legendFormat":"RX {{device}}"},
        {"expr":"sum by(device) (rate(node_network_transmit_bytes_total{job=\"$job\",instance=~\"$instance\",device=~\"$iface\",device!=\"lo\"}[$__rate_interval]))","legendFormat":"TX {{device}}"}],
      "fieldConfig":{"defaults":{"unit":"Bps"}} },

    { "type":"timeseries","title":"Network errors / drops – $iface","id":28,"gridPos":{"h":8,"w":12,"x":12,"y":20},"datasource":"Prometheus",
      "targets":[
        {"expr":"sum by(device) (rate(node_network_receive_errs_total{job=\"$job\",instance=~\"$instance\",device=~\"$iface\",device!=\"lo\"}[$__rate_interval]))","legendFormat":"RX errs {{device}}"},
        {"expr":"sum by(device) (rate(node_network_transmit_errs_total{job=\"$job\",instance=~\"$instance\",device=~\"$iface\",device!=\"lo\"}[$__rate_interval]))","legendFormat":"TX errs {{device}}"},
        {"expr":"sum by(device) (rate(node_network_receive_drop_total{job=\"$job\",instance=~\"$instance\",device=~\"$iface\",device!=\"lo\"}[$__rate_interval]))","legendFormat":"RX drops {{device}}"},
        {"expr":"sum by(device) (rate(node_network_transmit_drop_total{job=\"$job\",instance=~\"$instance\",device=~\"$iface\",device!=\"lo\"}[$__rate_interval]))","legendFormat":"TX drops {{device}}"}] },

    { "type":"timeseries","title":"Disk I/O util % – $disk","id":29,"gridPos":{"h":8,"w":12,"x":0,"y":28},"datasource":"Prometheus",
      "targets":[
        {"expr":"sum by(device) (rate(node_disk_io_time_seconds_total{job=\"$job\",instance=~\"$instance\",device=~\"$disk\",device!~\"loop|ram|dm-\"}[$__rate_interval])) * 100","legendFormat":"{{device}}"}],
      "fieldConfig":{"defaults":{"unit":"percent","decimals":1}} },

    { "type":"stat","title":"CPU cores","id":26,"gridPos":{"h":4,"w":4,"x":12,"y":28},"datasource":"Prometheus",
      "targets":[{"expr":"count(count(node_cpu_seconds_total{job=\"$job\",instance=~\"$instance\",mode=\"idle\"}) by (cpu))"}] },

    { "type":"table","title":"OS / Kernel","id":27,"gridPos":{"h":8,"w":8,"x":16,"y":28},"datasource":"Prometheus",
      "transformations":[
        {"id":"labelsToFields","options":{"mode":"columns"}},
        {"id":"filterFieldsByName","options":{"include":{"names":["instance","machine","release","sysname","version"]}}}],
      "targets":[{"expr":"max by(instance, machine, release, sysname, version) (node_uname_info{job=\"$job\",instance=~\"$instance\"})","instant":true}]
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
    folder: 'VPS – Proxmox-like'
    type: file
    options:
      path: ${BASE_DIR}
      recursive: false
      allowUiUpdates: true
YAML
