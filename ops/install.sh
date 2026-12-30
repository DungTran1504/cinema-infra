#!/usr/bin/env bash
# Cài VM4 (cinema-ops): Docker + k6 (bản ghim), chép ops/, sinh .env, docker compose up.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
source "$ROOT/versions.env"
ENV="$ROOT/secrets/gcp.env"
kv() { grep "^$1=" "$ENV" | cut -d= -f2-; }
domain=$(grep -ho 'admin\.[a-z0-9.-]*' "$ROOT"/../cinema-be/deploy/values/gcp/core-api.yaml | head -1 | sed 's/^admin\.//')
[ -n "$domain" ] && [ "$domain" != DOMAIN ] || { echo "chưa chạy scripts/set-domain.sh"; exit 1; }
mk=$(kv _grafana.ADMIN_PASSWORD) && [ -n "$mk" ] && tk=$(kv _grafana.TUNNEL_TOKEN) && [ -n "$tk" ] \
  || { echo "secrets/gcp.env thiếu _grafana.ADMIN_PASSWORD hoặc _grafana.TUNNEL_TOKEN (mật khẩu rỗng thì Grafana nhận admin/admin)"; exit 1; }
umask 077
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
cp -R "$ROOT/ops" "$TMP/ops"
# Container chạy bằng tài khoản khác nên phải đọc được cấu hình; chỉ .env (có mật khẩu) là kín.
chmod -R u=rwX,go=rX "$TMP/ops"
cat > "$TMP/ops/.env" <<ENVEOF
PROMETHEUS_IMAGE=$PROMETHEUS_IMAGE
LOKI_IMAGE=$LOKI_IMAGE
GRAFANA_IMAGE=$GRAFANA_IMAGE
CLOUDFLARED_IMAGE=$CLOUDFLARED_IMAGE
DOMAIN=$domain
GRAFANA_ADMIN_PASSWORD=$mk
GRAFANA_TUNNEL_TOKEN=$tk
ENVEOF
chmod 600 "$TMP/ops/.env"
COPYFILE_DISABLE=1 tar -C "$TMP" -czf "$TMP/ops.tgz" ops
remote="set -e
command -v docker >/dev/null || { curl -fsSL https://get.docker.com | sudo sh; }
command -v k6 >/dev/null || { curl -fsSL https://github.com/grafana/k6/releases/download/$K6_VERSION/k6-$K6_VERSION-linux-amd64.tar.gz | sudo tar xz -C /usr/local/bin --strip-components 1; }
rm -rf ~/ops && tar xzf - -C ~ && cd ~/ops && sudo docker compose up -d --force-recreate
san() { # Grafana không mở cổng ra ngoài container nên gọi theo IP của nó
  g=\$(sudo docker inspect -f '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}' ops-grafana-1)
  for u in 10.10.0.20:9090/-/ready 10.10.0.20:3100/ready \$g:3000/api/health; do curl -fsS -m 3 -o /dev/null http://\$u || return 1; done
}
for i in \$(seq 60); do san 2>/dev/null && { sudo docker compose ps; echo 'VM4 sẵn sàng: Prometheus, Loki, Grafana'; exit 0; }; sleep 3; done
sudo docker compose ps; echo 'VM4 chưa sẵn sàng sau 3 phút: xem sudo docker logs ops-prometheus-1 (hoặc ops-loki-1, ops-grafana-1)'; exit 1"
"$ROOT/gcp/ssh.sh" cinema-ops "$remote" < "$TMP/ops.tgz"
