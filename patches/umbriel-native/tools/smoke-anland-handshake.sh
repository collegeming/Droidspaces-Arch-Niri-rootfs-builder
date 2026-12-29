#!/usr/bin/env bash
set -euo pipefail

if [[ $# -lt 6 || $# -gt 7 ]]; then
  echo "usage: $0 DAEMON CONSUMER UMBRIEL CONFIG RUNTIME_DIR SOCKET [ready|absent|late]" >&2
  exit 2
fi

daemon=$1
consumer=$2
umbriel=$3
config=$4
runtime=$5
socket=$6
mode=${7:-ready}
case $mode in ready|absent|late) ;; *) exit 2 ;; esac
unset ANLAND_INITIAL_CONNECT_WAIT_MS

mkdir -p "$runtime"
chmod 700 "$runtime"
[[ ! -e "$socket" && ! -L "$socket" ]] || { echo 'refusing to remove an existing socket' >&2; exit 2; }

"$daemon" "$socket" > smoke-anland-daemon.log 2>&1 &
daemon_pid=$!
consumer_pid=
probe_pid=
start_consumer() {
  "$consumer" "$socket" 20000 > smoke-anland-consumer.log 2>&1 &
  consumer_pid=$!
}

cleanup() {
  local pid
  for pid in "$probe_pid" "$consumer_pid" "$daemon_pid"; do
    [[ -n $pid ]] || continue
    kill "$pid" 2>/dev/null || true
    wait "$pid" 2>/dev/null || true
  done
  if [[ -S $socket ]]; then rm -f -- "$socket"; fi
}
trap cleanup EXIT

for _ in $(seq 1 50); do
  [[ -S "$socket" ]] && break
  sleep 0.1
done
[[ -S "$socket" ]]
case $mode in
  ready) start_consumer; sleep 1 ;;
  late) export ANLAND_INITIAL_CONNECT_WAIT_MS=120000 ;;
esac

echo "case=$mode"
timeout --kill-after=2 12 env -u WLR_RENDER_DRM_DEVICE -u ANLAND_DRM_DEVICE \
  UMBRIEL_ANLAND_SOCKET="$socket" \
  XDG_RUNTIME_DIR="$runtime" \
  WLR_RENDERER_ALLOW_SOFTWARE=1 \
  WLR_LOG=info \
  "$umbriel" -c "$config" > smoke-anland-umbriel.log 2>&1 &
probe_pid=$!
if [[ $mode == late ]]; then
  # Delay relative to the actual pickup attempt, not runner startup time.
  for _ in $(seq 1 50); do
    grep -q 'waiting for consumer (up to 1200 attempts)' smoke-anland-umbriel.log && break
    kill -0 "$probe_pid" || break
    sleep 0.1
  done
  grep -q 'waiting for consumer (up to 1200 attempts)' smoke-anland-umbriel.log || { cat smoke-anland-umbriel.log; exit 1; }
  sleep 3
  kill -0 "$probe_pid"
  echo 'still waiting after 3s; starting consumer'
  start_consumer
fi
rc=0
wait "$probe_pid" || rc=$?
probe_pid=

echo "umbriel_rc=$rc"
cat smoke-anland-umbriel.log
cat smoke-anland-daemon.log
if [[ $mode == absent ]]; then
  [[ $rc == 1 ]]
  grep -q 'waiting for consumer (up to 20 attempts)' smoke-anland-umbriel.log
  grep -q 'anland: initial connect failed' smoke-anland-umbriel.log
  if grep -q 'anland: native output' smoke-anland-umbriel.log; then exit 1; fi
  echo 'PASS: missing consumer fails without announcing an output'
  exit 0
fi
cat smoke-anland-consumer.log

case "$rc" in
  1|124) ;;
  *) echo "unexpected umbriel exit: $rc" >&2; exit 1 ;;
esac

grep -q "using native Anland output backend" smoke-anland-umbriel.log
grep -q "anland: native output 1280x800" smoke-anland-umbriel.log
grep -q "producer connected" smoke-anland-daemon.log
grep -q "screen info 1280x800 fmt=1" smoke-anland-daemon.log
echo "PASS: $mode consumer handshake (no GPU presentation asserted)"
