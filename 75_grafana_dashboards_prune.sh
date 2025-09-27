#!/usr/bin/env bash
set -euo pipefail

# Logs simples (on garde 90_lib.sh si présent)
log(){ echo "[+] $*"; }
info(){ echo "[*] $*"; }
warn(){ echo "[!] $*" >&2; }

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Charge env (facultatif)
if [[ -f "$SCRIPT_DIR/90_lib.sh" ]]; then
  # shellcheck disable=SC1091
  source "$SCRIPT_DIR/90_lib.sh"
  load_env
fi

# -------- Config depuis .env --------
APPS="${MON_DASH_APPS:-vps-basics}"
DO_PRUNE="${MON_DASH_PRUNE:-false}"   # "true"/"false"
DRY_RUN=false

# URL Grafana (par défaut via MON_DOMAIN)
: "${GRAFANA_URL:=https://${MON_DOMAIN:-grafana.by-research.be}}"

# Token OBLIGATOIRE pour l’API (pas de user/pass)
TOKEN="${MON_TOKEN_ADMIN:-}"
if [[ -z "$TOKEN" ]]; then
  info "MON_TOKEN_ADMIN absent : l’API folders sera ignorée (providers/JSON supprimés quand même)."
fi
AUTH=()
[[ -n "$TOKEN" ]] && AUTH=(-H "Authorization: Bearer $TOKEN")

# -------- Arguments --------
for arg in "$@"; do
  case "$arg" in
    --prune) DO_PRUNE=true ;;
    --dry-run) DRY_RUN=true ;;
    *) ;;
  esac
done

log "Dashboards: apps=${APPS}"
if [[ "$DO_PRUNE" == "true" ]]; then
  if [[ "$DRY_RUN" == "true" ]]; then info "Prune enabled (dry-run)"; else info "Prune enabled"; fi
fi

# -------- Helpers --------
changed=0
mark_changed(){ changed=1; }

grafana_api() {        # GET (token only)
  local path="$1"
  [[ ${#AUTH[@]} -gt 0 ]] || return 1
  curl -fsS "${AUTH[@]}" "${GRAFANA_URL}${path}"
}

grafana_api_delete() { # DELETE (token only)
  local path="$1"
  [[ ${#AUTH[@]} -gt 0 ]] || return 1
  curl -fsS -X DELETE "${AUTH[@]}" "${GRAFANA_URL}${path}" >/dev/null
}

# Assure jq si on doit parler à l’API
ensure_jq(){
  command -v jq >/dev/null 2>&1 && return 0
  apt-get update -y >/dev/null 2>&1 || true
  apt-get install -y jq >/dev/null 2>&1 || true
}

delete_folder_by_name() {
  local name="$1"
  [[ -n "$TOKEN" ]] || { info "Pas de token; skip delete folder '$name'"; return 0; }

  ensure_jq
  local resp uid
  resp="$(grafana_api "/api/search?type=dash-folder" || true)"
  [[ -n "$resp" ]] || { info "API vide; skip delete folder '$name'"; return 0; }
  uid="$(echo "$resp" | jq -r --arg NAME "$name" '.[] | select(.title==$NAME) | .uid' | head -n1)"
  if [[ -z "$uid" || "$uid" == "null" ]]; then
    info "Folder '$name' non trouvé (déjà supprimé ?)"
    return 0
  fi

  if [[ "$DRY_RUN" == "true" ]]; then
    info "[dry-run] would DELETE folder '$name' (uid=$uid)"
    return 0
  fi

  # DELETE (on force la suppression d’éventuelles alert rules liées au folder)
  local tmp http body
  tmp="$(mktemp)"
  http="$(curl -sS -w '%{http_code}' -o "$tmp" \
          "${AUTH[@]}" \
          -X DELETE "${GRAFANA_URL}/api/folders/${uid}?forceDeleteRules=true" || true)"
  body="$(cat "$tmp")"; rm -f "$tmp"

  if [[ "$http" == "200" || "$http" == "204" ]]; then
    echo "pruned:folder:$name (uid=$uid)"
    mark_changed
  else
    warn "Failed to delete folder '$name' (uid=$uid) – HTTP $http"
    [[ -n "$body" ]] && warn "Grafana says: $body"
  fi
}

# -------- Ensure dirs --------
mkdir -p /var/lib/grafana/dashboards /etc/grafana/provisioning/dashboards
chown -R grafana:grafana /var/lib/grafana/dashboards

# -------- Provision apps demandées --------
for app in ${APPS}; do
  script="${SCRIPT_DIR}/dashboards/${app}.sh"
  if [[ -x "${script}" ]]; then
    out="$("${script}")" || true
    echo "${out}"
    if grep -q '^updated:' <<<"${out}"; then mark_changed; fi
  else
    warn "Dashboard script not found or not executable: ${script}"
  fi
done

# -------- PRUNE: retirer tout ce qui n’est pas listé --------
if [[ "$DO_PRUNE" == "true" ]]; then
  while IFS= read -r prov; do
    app="$(basename "${prov%.*}")"
    # garder si demandé
    keep=false
    for wanted in $APPS; do [[ "$wanted" == "$app" ]] && keep=true && break; done
    $keep && continue

    base_dir="/var/lib/grafana/dashboards/${app}"
    prov_file="/etc/grafana/provisioning/dashboards/${app}.yml"
    dash_file="${base_dir}/dashboard.json"

    # Lit le nom du dossier Grafana (pour suppression API) AVANT de supprimer le provider
    folder_name="$(grep -E '^[[:space:]]*folder[[:space:]]*:' "$prov_file" 2>/dev/null \
      | head -n1 \
      | sed -E "s/^[[:space:]]*folder[[:space:]]*:[[:space:]]*//; s/^['\"]//; s/['\"]$//")"

    if [[ "$DRY_RUN" == "true" ]]; then
      [[ -f "$prov_file" ]] && info "[dry-run] would remove: $prov_file"
      [[ -f "$dash_file" ]] && info "[dry-run] would remove: $dash_file"
      [[ -d "$base_dir" ]]  && info "[dry-run] would rmdir:  $base_dir (if empty)"
      [[ -n "$folder_name" ]] && info "[dry-run] would attempt API delete folder: $folder_name"
    else
      if [[ -f "$prov_file" ]]; then rm -f "$prov_file"; echo "pruned:$prov_file"; mark_changed; fi
      if [[ -f "$dash_file" ]]; then rm -f "$dash_file"; echo "pruned:$dash_file"; mark_changed; fi
      rmdir "$base_dir" 2>/dev/null || true
      [[ -n "$folder_name" ]] && delete_folder_by_name "$folder_name"
    fi
  done < <(find /etc/grafana/provisioning/dashboards -maxdepth 1 -type f -name '*.yml' -print)
fi

# -------- Restart conditionnel --------
if [[ $changed -eq 1 ]]; then
  systemctl restart grafana-server
  info "Grafana restarted (dashboards updated)"
else
  info "No dashboard changes; Grafana left running"
fi
