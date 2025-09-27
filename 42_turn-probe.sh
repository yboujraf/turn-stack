#!/usr/bin/env bash
set -u  # (don’t use -e so tests can fail without aborting)

# --- defaults (overridable via env or flags) ---
TURN_DOMAIN="${TURN_DOMAIN:-}"
TURN_USER="${TURN_USER:-}"
TURN_PASS="${TURN_PASS:-}"
UDP_PORT="${TURN_UDP_PORT:-3478}"
TLS_PORT="${TURN_TLS_PORT:-5349}"
REPEATS="${TURN_REPEATS:-1}"   # how many times to try each probe

usage() {
  cat <<USAGE
Usage:
  TURN_DOMAIN=host TURN_USER=user TURN_PASS=pass ./turn_probe.sh [options]
or
  ./turn_probe.sh -d host -u user -p pass [-U 3478] [-T 5349] [-r 1]

Options:
  -d   TURN domain (eg. turn.by-research.be)
  -u   TURN username
  -p   TURN password
  -U   UDP port    (default: 3478)
  -T   TLS port    (default: 5349)
  -r   repeats per probe (default: 1)
USAGE
}

# --- flags ---
while getopts ":d:u:p:U:T:r:h" opt; do
  case "$opt" in
    d) TURN_DOMAIN="$OPTARG" ;;
    u) TURN_USER="$OPTARG" ;;
    p) TURN_PASS="$OPTARG" ;;
    U) UDP_PORT="$OPTARG" ;;
    T) TLS_PORT="$OPTARG" ;;
    r) REPEATS="$OPTARG" ;;
    h) usage; exit 0 ;;
    \?) echo "Unknown option: -$OPTARG" >&2; usage; exit 2 ;;
    :) echo "Missing argument for -$OPTARG" >&2; usage; exit 2 ;;
  esac
done

[[ -n "$TURN_DOMAIN" && -n "$TURN_USER" && -n "$TURN_PASS" ]] || { usage; exit 2; }

# --- install client if missing (idempotent) ---
need_sudo=""
if [[ $EUID -ne 0 ]]; then
  if command -v sudo >/dev/null 2>&1; then need_sudo="sudo"; else
    echo "[!] Please run as root or install sudo." >&2; exit 1
  fi
fi

if ! command -v turnutils_uclient >/dev/null 2>&1; then
  echo "[+] Installing coturn (client tools)…"
  $need_sudo apt-get update -y >/dev/null
  $need_sudo apt-get install -y coturn >/dev/null
fi

ok_udp=0 ok_tls=0
dur_udp=0 dur_tls=0

run_probe() { # kind udp|tls port
  local kind="$1" port="$2" i rc=1
  for i in $(seq 1 "$REPEATS"); do
    local t0 t1
    t0=$(date +%s%3N)
    if [[ "$kind" == "udp" ]]; then
      turnutils_uclient -y -m 1 -n 1 -u "$TURN_USER" -w "$TURN_PASS" "$TURN_DOMAIN" -p "$port" >/tmp/turn_udp.log 2>&1
      rc=$?
    else
      turnutils_uclient -t -S -y -m 1 -n 1 -u "$TURN_USER" -w "$TURN_PASS" "$TURN_DOMAIN" -p "$port" >/tmp/turn_tls.log 2>&1
      rc=$?
    fi
    t1=$(date +%s%3N)
    local dt_ms=$((t1 - t0))
    if [[ $rc -eq 0 ]]; then
      echo "[OK] $kind probe #$i in ${dt_ms}ms"
      echo "$dt_ms"
      return 0
    else
      echo "[FAIL] $kind probe #$i (rc=$rc)"
    fi
  done
  echo ""
  return 1
}

echo "[*] Target: $TURN_DOMAIN  user=$TURN_USER  UDP:$UDP_PORT TLS:$TLS_PORT  repeats=$REPEATS"
echo "---- UDP $UDP_PORT ----"
ms=$(run_probe udp "$UDP_PORT"); rc=$?
if [[ $rc -eq 0 ]]; then ok_udp=1; dur_udp="$ms"; fi

echo "---- TLS $TLS_PORT ----"
ms=$(run_probe tls "$TLS_PORT"); rc=$?
if [[ $rc -eq 0 ]]; then ok_tls=1; dur_tls="$ms"; fi

echo
echo "Summary:"
printf "  UDP  %-5s : %s\n" "$UDP_PORT" "$([[ $ok_udp -eq 1 ]] && echo "OK (${dur_udp}ms)" || echo "FAIL (see /tmp/turn_udp.log)")"
printf "  TLS  %-5s : %s\n" "$TLS_PORT" "$([[ $ok_tls -eq 1 ]] && echo "OK (${dur_tls}ms)" || echo "FAIL (see /tmp/turn_tls.log)")"

# Exit non-zero if any failed
if [[ $ok_udp -eq 1 && $ok_tls -eq 1 ]]; then exit 0; else exit 1; fi
