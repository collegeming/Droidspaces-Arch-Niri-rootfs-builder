#!/usr/bin/env bash
set -euo pipefail

if [[ $# -ne 6 ]]; then
  echo "usage: $0 DAEMON CONSUMER UMBRIEL CONFIG RUNTIME_DIR SOCKET" >&2
  exit 2
fi

daemon=$1
consumer=$2
umbriel=$3
config=$4
runtime=$5
socket=$6

mkdir -p "$runtime"
chmod 700 "$runtime"
rm -f "$socket"

"$daemon" "$socket" > smoke-anland-daemon.log 2>&1 &
daemon_pid=$!
"$consumer" "$socket" 20000 > smoke-anland-consumer.log 2>&1 &
consumer_pid=$!

cleanup() {
  kill "$consumer_pid" "$daemon_pid" 2>/dev/null || true
  wait "$consumer_pid" 2>/dev/null || true
  wait "$daemon_pid" 2>/dev/null || true
}
trap cleanup EXIT

for _ in $(seq 1 50); do
  [[ -S "$socket" ]] && break
  sleep 0.1
done
[[ -S "$socket" ]]
sleep 1

set +e
timeout 8 env -u WLR_RENDER_DRM_DEVICE -u ANLAND_DRM_DEVICE \
  UMBRIEL_ANLAND_SOCKET="$socket" \
  XDG_RUNTIME_DIR="$runtime" \
  WLR_RENDERER_ALLOW_SOFTWARE=1 \
  WLR_LOG=info \
  "$umbriel" -c "$config" > smoke-anland-umbriel.log 2>&1
rc=$?
set -e

echo "umbriel_rc=$rc"
cat smoke-anland-umbriel.log
cat smoke-anland-daemon.log
cat smoke-anland-consumer.log

case "$rc" in
  1|124) ;;
  *) echo "unexpected umbriel exit: $rc" >&2; exit 1 ;;
esac

grep -q "using native Anland output backend" smoke-anland-umbriel.log
grep -q "anland: native output 1280x800" smoke-anland-umbriel.log
grep -q "producer connected" smoke-anland-daemon.log
grep -q "screen info 1280x800 fmt=1" smoke-anland-daemon.log
