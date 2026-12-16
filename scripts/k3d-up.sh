#!/usr/bin/env bash
# Dựng cụm k3d "cinema": 3 server (etcd nhúng), Traefik ở localhost:8088, metrics-server cho HPA.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
# Không đổi context đang dùng của người dùng; mọi lệnh ghim cụm k3d.
kubectl() { command kubectl --context k3d-cinema "$@"; }
source "$ROOT/versions.env"
if ! k3d cluster list cinema >/dev/null 2>&1; then
  k3d cluster create cinema --servers 3 --image "$K3S_IMAGE" -p "8088:80@loadbalancer" --wait --kubeconfig-switch-context=false
fi
"$ROOT/scripts/k3d-pin-ips.sh"
kubectl -n kube-system rollout status deploy/metrics-server --timeout=180s
kubectl create namespace cinema --dry-run=client -o yaml | kubectl apply -f - >/dev/null
echo "Cụm k3d-cinema sẵn sàng"
