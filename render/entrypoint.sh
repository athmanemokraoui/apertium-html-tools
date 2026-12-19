#!/usr/bin/env sh
set -eu

PORT="${PORT:-10000}"
sed "s/__PORT__/${PORT}/g" /opt/nginx.conf.template > /etc/nginx/conf.d/default.conf
rm -f /etc/nginx/sites-enabled/default

# Relaunch APy automatically if it dies: a few seconds of 502 instead of a dead
# service until the next deploy (Render only restarts the container on deploy).
supervise_apy() {
  set +e
  while true; do
    # Unload idle pipelines after 60 s to limit memory use on the 512 MB plan
    # (the previous 300 s kept every loaded pipeline resident for 5 minutes).
    apertium-apy /usr/share/apertium/modes \
      --port 2737 \
      --max-idle-secs 60 \
      --lang-names /opt/apertium-apy/langNames.db
    status="$?"
    echo "$(date -u '+%Y-%m-%dT%H:%M:%SZ') apertium-apy exited with status ${status}, relaunch in 3 s" >&2
    sleep 3
  done
}
supervise_apy &
APY_SUPERVISOR_PID="$!"

cleanup() {
  kill "$APY_SUPERVISOR_PID" 2>/dev/null || true
}
trap cleanup INT TERM EXIT

exec nginx -g 'daemon off;'
