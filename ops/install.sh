#!/usr/bin/env bash
# Cài VM4 (cinema-ops): Docker + k6 (bản ghim), chép ops/, sinh .env, docker compose up.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
source "$ROOT/versions.env"
ENV="$ROOT/secrets/gcp.env"
kv() { grep "^$1=" "$ENV" | cut -d= -f2-; }
domain=$(grep -ho 'admin\.[a-z0-9.-]*' "$ROOT"/../cinema-be/deploy/values/gcp/core-api.yaml | head -1 | sed 's/^admin\.//')
[ -n "$domain" ] && [ "$domain" != DOMAIN ] || { echo "chưa chạy scripts/set-domain.sh"; exit 1; }
umask 077
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
cp -R "$ROOT/ops" "$TMP/ops"
cat > "$TMP/ops/.env" <<ENVEOF
PROMETHEUS_IMAGE=$PROMETHEUS_IMAGE
LOKI_IMAGE=$LOKI_IMAGE
GRAFANA_IMAGE=$GRAFANA_IMAGE
CLOUDFLARED_IMAGE=$CLOUDFLARED_IMAGE
DOMAIN=$domain
GRAFANA_ADMIN_PASSWORD=$(kv _grafana.ADMIN_PASSWORD)
GRAFANA_TUNNEL_TOKEN=$(kv _grafana.TUNNEL_TOKEN)
ENVEOF
tar -C "$TMP" -czf "$TMP/ops.tgz" ops
remote="set -e
command -v docker >/dev/null || { curl -fsSL https://get.docker.com | sudo sh; }
command -v k6 >/dev/null || { curl -fsSL https://github.com/grafana/k6/releases/download/$K6_VERSION/k6-$K6_VERSION-linux-amd64.tar.gz | sudo tar xz -C /usr/local/bin --strip-components 1; }
rm -rf ~/ops && tar xzf - -C ~ && cd ~/ops && sudo docker compose up -d && sudo docker compose ps"
"$ROOT/gcp/ssh.sh" cinema-ops "$remote" < "$TMP/ops.tgz"
