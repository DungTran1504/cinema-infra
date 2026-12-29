#!/usr/bin/env bash
# Dựng trọn cụm GCP theo thứ tự; mỗi bước tạo tài nguyên đều hỏi trước (YES=1 để bỏ qua).
# Cần: gcloud đã đăng nhập, secrets/gcp.env đủ (token Cloudflare), set-domain.sh đã chạy.
set -euo pipefail
source "$(dirname "$0")/config.sh"
kc() { kubectl --context cinema-gcp "$@"; }
thieu=$(grep '<NGUOI_DUNG_DIEN>' "$ROOT/secrets/gcp.env" | cut -d= -f1 | xargs || true)
[ -z "$thieu" ] || { echo "secrets/gcp.env còn ô <NGUOI_DUNG_DIEN>: $thieu (xem gcp/CLOUDFLARE.md; dòng r2-backup.* không còn dùng, xóa đi)"; exit 1; }
# Quên set-domain.sh thì tới ops/install.sh mới dừng, khi máy đã chạy ⇒ kiểm ngay đây.
ten() { sed 's/#.*//' "$1" 2>/dev/null | grep -o 'admin\.[A-Za-z0-9.-]*' | head -1 | sed 's/^admin\.//' || true; }
be="$ROOT/../cinema-be/deploy/values/gcp"; fe="$ROOT/../cinema-fe/deploy/values/gcp"
con=$(cat "$be"/*.yaml "$fe"/*.yaml 2>/dev/null | sed 's/#.*//' | grep -c DOMAIN || true)
mien_be=$(ten "$be/core-api.yaml"); mien_fe=$(ten "$fe/cinema-admin.yaml")
[ "$con" = 0 ] && [ -n "$mien_be" ] && [ "$mien_be" = "$mien_fe" ] \
  || { echo "values GCP chưa đúng tên miền (cinema-be: '$mien_be', cinema-fe: '$mien_fe', còn $con dòng DOMAIN): chạy scripts/set-domain.sh <domain>"; exit 1; }
[ -f "$ROOT/secrets/gcp-jwt/private.pem" ] || "$ROOT/scripts/gen-jwt.sh"

"$ROOT/gcp/backup-bucket.sh"
"$ROOT/gcp/network.sh"
"$ROOT/gcp/vms.sh"
"$ROOT/gcp/k3s-install.sh"
"$ROOT/gcp/kubeconfig.sh"
"$ROOT/gcp/tunnel.sh" start
"$ROOT/gcp/harden-system.sh"

helm repo add cnpg https://cloudnative-pg.github.io/charts >/dev/null 2>&1 || true
helm repo update cnpg >/dev/null
helm upgrade --install cnpg cnpg/cloudnative-pg --kube-context cinema-gcp --version "$CNPG_CHART_VERSION" \
  -n cnpg-system --create-namespace --wait --timeout 5m
KUBE_CONTEXT=cinema-gcp "$ROOT/scripts/apply-secrets.sh" "$ROOT/secrets/gcp.env"
helm upgrade --install cinema-data "$ROOT/charts/cinema-data" --kube-context cinema-gcp -n cinema \
  -f "$ROOT/charts/cinema-data/values-gcp.yaml" \
  --set-string postgres.backup.destinationPath="gs://$BACKUP_BUCKET/cinema-pg" --history-max 10
kc -n cinema wait cluster/cinema-pg --for=condition=Ready --timeout=900s
kc -n cinema rollout status sts/redis --timeout=300s
kc -n cinema rollout status sts/redis-sentinel --timeout=300s
helm upgrade --install cinema-edge "$ROOT/charts/cinema-edge" --kube-context cinema-gcp -n cinema --wait --history-max 10
"$ROOT/monitoring/install.sh"
"$ROOT/ops/install.sh"
KUBE_CONTEXT=cinema-gcp "$ROOT/scripts/verify-gcp-cluster.sh"
KUBE_CONTEXT=cinema-gcp "$ROOT/scripts/verify-postgres.sh"
KUBE_CONTEXT=cinema-gcp "$ROOT/scripts/verify-redis.sh" quick

if [ -n "${IMAGE_REGISTRY:-}" ] && [ -n "${TAG:-}" ]; then
  for s in core-api booking-service realtime-gateway payment-mock; do
    KUBE_CONTEXT=cinema-gcp "$ROOT/../cinema-be/deploy/deploy.sh" "$s" "$TAG" gcp
  done
else
  echo "Bước cuối: deploy 4 service — GitHub → Actions → deploy → Run workflow (env gcp, tick 4 service)"
fi
echo "cụm GCP sẵn sàng. Deploy trên GitHub → Actions → deploy (env gcp): cinema-be trước, rồi cinema-fe; mỗi repo một runner (gcp/runner-install.sh <owner>/<repo>), xem gcp/RUNBOOK.md mục 1"
