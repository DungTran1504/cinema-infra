#!/usr/bin/env bash
# Cài hạ tầng dữ liệu lên cụm k3d: operator CNPG (chart chính thức) → Secret → chart cinema-data.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
source "$ROOT/versions.env"
CTX=${KUBE_CONTEXT:-k3d-cinema}
kubectl() { command kubectl --context "$CTX" "$@"; }

helm repo add cnpg https://cloudnative-pg.github.io/charts >/dev/null 2>&1 || true
helm repo update cnpg >/dev/null
helm upgrade --install cnpg cnpg/cloudnative-pg --kube-context "$CTX" --version "$CNPG_CHART_VERSION" \
  -n cnpg-system --create-namespace --wait --timeout 5m

KUBE_CONTEXT=$CTX "$ROOT/scripts/apply-secrets.sh" "$ROOT/secrets/k3d.env"

helm upgrade --install cinema-data "$ROOT/charts/cinema-data" --kube-context "$CTX" -n cinema \
  -f "$ROOT/charts/cinema-data/values-k3d.yaml" --history-max 10
kubectl -n cinema wait cluster/cinema-pg --for=condition=Ready --timeout=600s
kubectl -n cinema rollout status sts/redis --timeout=180s
kubectl -n cinema rollout status sts/redis-sentinel --timeout=180s
echo "Hạ tầng dữ liệu sẵn sàng"
