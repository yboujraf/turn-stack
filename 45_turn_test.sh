#!/usr/bin/env bash
set -euo pipefail

# Simple functional tests against your TURN server.
# - Reads ./.env via 90_lib.sh (TURN_DOMAIN, TURN_USER, TURN_PASS).
# - Runs UDP/3478 test and TLS-over-TCP/5349 test.
# - Also prints certificate summary from 5349 using openssl.
#
# Optional: you can override vars inline, e.g.
#   TURN_DOMAIN=turn.example.com TURN_USER=foo TURN_PASS=bar ./45_turn_test.sh

source ./90_lib.sh; load_env

TURN_DOMAIN="${TURN_DOMAIN:?TURN_DOMAIN missing}"
TURN_USER="${TURN_USER:?TURN_USER missing}"
TURN_PASS="${TURN_PASS:?TURN_PASS missing}"

bold() { printf "\033[1m%s\033[0m\n" "$*"; }
ok()   { printf "  [OK] %s\n" "$*"; }
bad()  { printf "  [ERR] %s\n" "$*" >&2; }

need_bin() { command -v "$1" >/dev/null 2>&1 || { bad "Missing $1"; exit 1; }; }

need_bin openssl
# turnutils_uclient is packaged with 'coturn' on Debian/Ubuntu
if ! command -v turnutils_uclient >/dev/null 2>&1; then
  echo "turnutils_uclient not found. On Ubuntu/Debian: sudo apt-get install -y coturn"
  exit 2
fi

bold "Target"
echo "  TURN_DOMAIN: ${TURN_DOMAIN}"
echo "  TURN_USER  : ${TURN_USER}"

# --- UDP 3478 ---
bold "UDP 3478 (TURN over UDP)"
set +e
OUT_UDP="$(turnutils_uclient -S -u "$TURN_USER" -w "$TURN_PASS" -p 3478 -y "$TURN_DOMAIN" -m 1 2>&1)"
RC_UDP=$?
set -e
echo "$OUT_UDP" | tail -n +1 | sed 's/^/    /'
if echo "$OUT_UDP" | grep -q "Total lost packets 0"; then
  ok "UDP 3478 looks good"
else
  bad "UDP 3478 shows packet loss or failure"
fi

# --- TLS over TCP 5349 ---
bold "TLS 5349 (TURN over TLS/TCP)"
set +e
OUT_TLS="$(turnutils_uclient -S -t -u "$TURN_USER" -w "$TURN_PASS" -p 5349 -y "$TURN_DOMAIN" -m 1 2>&1)"
RC_TLS=$?
set -e
echo "$OUT_TLS" | tail -n +1 | sed 's/^/    /'
if echo "$OUT_TLS" | grep -q "Total lost packets 0"; then
  ok "TLS/TCP 5349 looks good"
else
  bad "TLS/TCP 5349 shows packet loss or failure"
fi

# --- Certificate sanity ---
bold "Certificate (openssl s_client on 5349)"
set +e
CERT="$(openssl s_client -connect "${TURN_DOMAIN}:5349" -servername "${TURN_DOMAIN}" </dev/null 2>/dev/null \
  | openssl x509 -noout -subject -issuer -enddate)"
RC_CERT=$?
set -e
if [[ $RC_CERT -eq 0 ]]; then
  echo "    $CERT" | sed 's/^/    /'
  ok "Certificate verified OK"
else
  bad "Certificate check failed"
fi

# --- Summary exit code ---
if [[ $RC_UDP -eq 0 && $RC_TLS -eq 0 && $RC_CERT -eq 0 ]]; then
  bold "Result: PASS"
  exit 0
else
  bold "Result: CHECK NEEDED"
  exit 3
fi
