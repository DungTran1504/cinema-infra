#!/usr/bin/env bash
# Dựng trọn cụm GCP theo thứ tự; mỗi bước tạo tài nguyên đều hỏi trước (YES=1 để bỏ qua).
# Cần: gcloud đã đăng nhập, secrets/gcp.env đủ (token Cloudflare), set-domain.sh đã chạy.
set -euo pipefail
source "$(dirname "$0")/config.sh"
kc() { kubectl --context cinema-gcp "$@"; }
[ -f "$ROOT/secrets/gcp.env" ] || { echo "thiếu secrets/gcp.env: chép từ secrets/gcp.env.example rồi điền (gcp/RUNBOOK.md mục 0)"; exit 1; }
# Chỉ in tên ô, không in giá trị.
thieu=$(grep -E '^[^#=]+=([[:space:]]*|.*<(NGUOI_DUNG_DIEN|rand)>.*)$' "$ROOT/secrets/gcp.env" | cut -d= -f1 | xargs || true)
[ -z "$thieu" ] || { echo "secrets/gcp.env còn ô trống, <rand> hoặc <NGUOI_DUNG_DIEN>: $thieu (xem gcp/CLOUDFLARE.md; dòng r2-backup.* không còn dùng, xóa đi)"; exit 1; }
# Quên set-domain.sh thì tới ops/install.sh mới dừng, khi máy đã chạy ⇒ kiểm ngay đây.
ten() { sed 's/#.*//' "$1" 2>/dev/null | grep -o 'admin\.[A-Za-z0-9.-]*' | head -1 | sed 's/^admin\.//' || true; }
be="$ROOT/../cinema-be/deploy/values/gcp"; fe="$ROOT/../cinema-fe/deploy/values/gcp"
con=$(cat "$be"/*.yaml "$fe"/*.yaml 2>/dev/null | sed 's/#.*//' | grep -c DOMAIN || true)
mien_be=$(ten "$be/core-api.yaml"); mien_fe=$(ten "$fe/cinema-admin.yaml")
[ "$con" = 0 ] && [ -n "$mien_be" ] && [ "$mien_be" = "$mien_fe" ] \
  || { echo "values GCP chưa đúng tên miền (cinema-be: '$mien_be', cinema-fe: '$mien_fe', còn $con dòng DOMAIN): chạy scripts/set-domain.sh <domain>"; exit 1; }
[ -f "$ROOT/secrets/gcp-jwt/private.pem" ] || run "$ROOT/scripts/gen-jwt.sh"

# Cụm mới không đẩy WAL vào thư mục còn WAL của cụm cũ (barman: "Expected empty archive") ⇒ dừng trước khi tạo máy.
kho="gs://$BACKUP_BUCKET"
con_nut() { # còn nút k3s nào thì là cụm đang sống, không phải cụm mới
  local n; for n in cinema-node-1 cinema-node-2 cinema-node-3; do
    if exists gcloud compute instances describe "$n" --zone "$(vm_field "$n" 2)"; then return 0; fi
  done; return 1
}
if ! con_nut && exists gcloud storage ls "$kho/cinema-pg/"; then
  echo "kho còn bản sao lưu của cụm cũ, cụm mới sẽ không sao lưu được. Dời nó đi rồi chạy lại: gcloud storage mv $kho/cinema-pg $kho/cinema-pg-cu-$(date +%Y%m%d)"; exit 1
fi

"$ROOT/gcp/backup-bucket.sh"
"$ROOT/gcp/network.sh"
"$ROOT/gcp/vms.sh"
"$ROOT/gcp/k3s-install.sh"
if [ "${DRY_RUN:-}" = 1 ]; then echo "[dry-run] các bước sau (kubeconfig, Helm, Secret, kiểm) cần cụm thật nên không in"; exit 0; fi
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
  --set-string postgres.backup.destinationPath="$kho/cinema-pg" --history-max 10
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
kc -n cinema wait cluster/cinema-pg --for=condition=ContinuousArchiving --timeout=600s \
  || { echo "cụm đã chạy nhưng sao lưu Postgres CHƯA chạy: xem gcp/RUNBOOK.md mục 3"; exit 1; }
echo "cụm GCP sẵn sàng. Deploy trên GitHub → Actions → deploy (env gcp): cinema-be trước, rồi cinema-fe; mỗi repo một runner (gcp/runner-install.sh <owner>/<repo>), xem gcp/RUNBOOK.md mục 1"
