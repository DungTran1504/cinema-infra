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
# k3d-pin-ips.sh với docker giả: gắn IP đang có thành IP cố định, từng container một, chờ server sẵn sàng rồi mới sang cái sau.
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
cat > "$TMP/docker" <<'STUB'
#!/bin/bash
echo "$*" >> "$LOG"
case "$1" in
  ps) printf '%s\n' $FAKE_NAMES ;;
  inspect) v="FAKE_$(echo "$2" | tr -- '-' '_')"; echo "${!v}" ;;
  exec) echo ok ;;
esac
STUB
chmod +x "$TMP/docker"
pin() { : > "$TMP/log"; PATH="$TMP:$PATH" LOG="$TMP/log" FAKE_NAMES="$1" "${@:2}" bash "$ROOT/scripts/k3d-pin-ips.sh" >/dev/null 2>&1; cat "$TMP/log"; }
P1=$(pin "k3d-cinema-serverlb k3d-cinema-server-0 k3d-cinema-server-1" \
  env FAKE_k3d_cinema_serverlb="loadbalancer 172.24.0.2 " FAKE_k3d_cinema_server_0="server 172.24.0.3 " FAKE_k3d_cinema_server_1="server 172.24.0.4 ")
check "k3d-pin-ips: gắn đúng IP đang có cho từng container (cả LB)" 'grep -q "network connect --ip 172.24.0.2 k3d-cinema k3d-cinema-serverlb" <<< "$P1" && grep -q "network connect --ip 172.24.0.3 k3d-cinema k3d-cinema-server-0" <<< "$P1" && grep -q "network connect --ip 172.24.0.4 k3d-cinema k3d-cinema-server-1" <<< "$P1"'
check "k3d-pin-ips: server sau chỉ dừng khi server trước đã sẵn sàng (etcd giữ đa số)" '[ "$(grep -nE "^(exec k3d-cinema-server-0|stop k3d-cinema-server-1)" <<< "$P1" | head -1 | cut -d" " -f2)" = k3d-cinema-server-0 ]'
P2=$(pin "k3d-cinema-server-0 k3d-cinema-tools" env FAKE_k3d_cinema_server_0="server 172.24.0.3 172.24.0.3" FAKE_k3d_cinema_tools="noRole 172.24.0.6 ")
check "k3d-pin-ips: đã cố định thì không dừng; bỏ qua container tools" 'grep -q "^inspect k3d-cinema-server-0" <<< "$P2" && ! grep -qE "^(stop|network)" <<< "$P2"'
P3=$(pin "k3d-cinema-server-0 k3d-cinema-serverlb" env FAKE_k3d_cinema_server_0="server 172.24.0.3 172.24.0.3" FAKE_k3d_cinema_serverlb="loadbalancer 172.24.0.2 ")
check "k3d-pin-ips: server đã cố định, chỉ còn LB ⇒ vẫn gắn LB (mảng rỗng với bash 3.2)" 'grep -q "network connect --ip 172.24.0.2 k3d-cinema k3d-cinema-serverlb" <<< "$P3"'
check "k3d-up.sh gọi k3d-pin-ips.sh" 'grep -q "k3d-pin-ips.sh" "$ROOT/scripts/k3d-up.sh"'
exit $fail
