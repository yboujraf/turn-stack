#!/usr/bin/env bash
set -euo pipefail
source ./90_lib.sh; load_env

APPS="${MON_DASH_APPS:-vps-basics}"
log "Dashboards: apps=${APPS}"

mkdir -p /var/lib/grafana/dashboards /etc/grafana/provisioning/dashboards
chown -R grafana:grafana /var/lib/grafana/dashboards

changed=0
for app in ${APPS}; do
  script="./dashboards/${app}.sh"
  if [[ -x "${script}" ]]; then
    out="$("${script}")" || true
    echo "${out}"
    # si le module a écrit au moins une ligne "updated:", on marquera un restart
    if grep -q '^updated:' <<<"${out}"; then
      changed=1
    fi
  else
    warn "Dashboard script not found or not executable: ${script}"
  fi
done

if [[ $changed -eq 1 ]]; then
  systemctl restart grafana-server
  info "Grafana restarted (dashboards updated)"
else
  info "No dashboard changes; Grafana left running"
fi
