#!/usr/bin/env sh
set -eu

PORT="${PORT:-10000}"
sed "s/__PORT__/${PORT}/g" /opt/nginx.conf.template > /etc/nginx/conf.d/default.conf
rm -f /etc/nginx/sites-enabled/default

# Shut down idle pipelines to limit memory use on small instances.
apertium-apy /usr/share/apertium/modes --port 2737 --max-idle-secs 300 &
APY_PID="$!"

cleanup() {
  kill "$APY_PID" 2>/dev/null || true
}
trap cleanup INT TERM EXIT

exec nginx -g 'daemon off;'
