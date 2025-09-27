#!/usr/bin/env bash
set -euo pipefail

PROM_YML="/etc/prometheus/prometheus.yml"
PROM_SVC="prometheus"

# If Prometheus runs on the same host as coturn, keep 127.0.0.1.
# If Prometheus runs in Docker or on another host, use a reachable host IP and open UFW.
TURN_METRICS_ADDR="${TURN_PROM_ADDR:-127.0.0.1}"
TURN_METRICS_PORT="${TURN_PROM_PORT:-9641}"
JOB_NAME="turn"

if [[ ! -f "$PROM_YML" ]]; then
  echo "[ERR] $PROM_YML not found. Install/start Prometheus on this host or adjust paths."
  exit 1
fi
if ! grep -q '^scrape_configs:' "$PROM_YML"; then
  echo "[ERR] $PROM_YML has no top-level 'scrape_configs:'; cannot append safely."
  exit 1
fi

cp -a "$PROM_YML" "${PROM_YML}.bak.$(date +%s)"

begin_re='^[[:space:]]# BEGIN turn job \(managed\)'
end_re='^[[:space:]]# END turn job \(managed\)'
tmp="$(mktemp)"
cat >"$tmp" <<EOF

  # BEGIN turn job (managed)
  - job_name: "${JOB_NAME}"
    scrape_interval: 15s
    static_configs:
      - targets: ["${TURN_METRICS_ADDR}:${TURN_METRICS_PORT}"]
  # END turn job (managed)
EOF

if grep -qE "$begin_re" "$PROM_YML"; then
  # replace existing managed block
  sed -i -e "/$begin_re/,/$end_re/{/$begin_re/{p; r $tmp
      }; /$end_re/p; d}" "$PROM_YML"
  echo "updated:$PROM_YML (replaced managed ${JOB_NAME} job)"
else
  printf "\n" >>"$PROM_YML"
  cat "$tmp" >>"$PROM_YML"
  echo "updated:$PROM_YML (appended managed ${JOB_NAME} job)"
fi
rm -f "$tmp"

if command -v promtool >/dev/null 2>&1; then
  promtool check config "$PROM_YML"
fi

systemctl reload "$PROM_SVC" 2>/dev/null || systemctl restart "$PROM_SVC"
systemctl is-active --quiet "$PROM_SVC" && echo "ok: ${PROM_SVC} reloaded"

echo "Check Prom targets UI: http://<prom-host>:9090/targets -> job='${JOB_NAME}' should be UP."
