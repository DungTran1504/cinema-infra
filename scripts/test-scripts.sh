#!/usr/bin/env bash
# Kiểm script cinema-infra không cần cụm: chạy khô gcloud, ghim project/context, cờ phát hiện nút chết.
set -u
ROOT=$(cd "$(dirname "$0")/.." && pwd)
fail=0
check() { if eval "$2"; then echo "OK   $1"; else echo "SAI  $1"; fail=1; fi; }
NET=$(DRY_RUN=1 PROJECT=demo bash "$ROOT/gcp/network.sh" 2>&1)
K3S=$(DRY_RUN=1 PROJECT=demo bash "$ROOT/gcp/k3s-install.sh" 2>&1)
TRAEFIK=$(cat "$ROOT/gcp/manifests/traefik-config.yaml")

check "IAP được vào cả SSH (22) lẫn API k3s (6443)" 'grep -q "35.235.240.0/20" <<< "$NET" && grep -q "tcp:6443" <<< "$NET"'
check "gcloud ghim project của script (CLOUDSDK_CORE_PROJECT)" '[ "$(PROJECT=demo bash -c "source \"$ROOT/gcp/config.sh\"; echo \$CLOUDSDK_CORE_PROJECT")" = demo ]'
check "k3s phát hiện nút chết nhanh (node-monitor-grace-period=20s) ở cả 3 nút" '[ "$(grep -c "node-monitor-grace-period=20s" <<< "$K3S")" = 3 ]'
check "Traefik giữ IP nguồn (externalTrafficPolicy: Local) để VM4 được miễn giới hạn" 'grep -q "externalTrafficPolicy: Local" <<< "$TRAEFIK"'
check "Traefik bỏ nhanh pod chết (dialTimeout ngắn)" 'grep -q "dialtimeout=5s" <<< "$TRAEFIK"'
check "không script nào đổi context toàn cục (use-context)" '! grep -rn "use-context" "$ROOT/scripts" "$ROOT/gcp" "$ROOT/monitoring" --include="*.sh" | grep -v "test-scripts.sh" | grep -q .'
check "k3d không tự đổi context của người dùng" 'grep -q -- "--kubeconfig-switch-context=false" "$ROOT/scripts/k3d-up.sh"'
check "mọi helm upgrade ghim --kube-context" '! grep -rn "helm upgrade" "$ROOT/scripts" "$ROOT/gcp" "$ROOT/monitoring" --include="*.sh" | grep -v -- "--kube-context" | grep -v "test-scripts.sh" | grep -q .'
exit $fail
