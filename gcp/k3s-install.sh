#!/usr/bin/env bash
# Cài k3s HA: node-1 khởi tạo etcd (--cluster-init), node-2/3 nhập cụm.
# Token đi qua stdin của SSH vào file 600 trên VM (K3S_TOKEN_FILE), không nằm trên dòng lệnh/log sudo.
# node-monitor-grace-period 20s (mặc định ~40–50s): gỡ endpoint của nút chết sớm để E4 phục vụ lại ≤ 60 giây.
set -euo pipefail
source "$(dirname "$0")/config.sh"
ENV="$ROOT/secrets/gcp.env"
token=$(grep '^_k3s.K3S_TOKEN=' "$ENV" | cut -d= -f2-)
[ -n "$token" ] || { echo "thiếu _k3s.K3S_TOKEN trong $ENV"; exit 1; }
confirm "Cài k3s $K3S_VERSION lên 3 nút"
TOKEN_DIR=/etc/rancher/k3s
TOKEN_FILE=$TOKEN_DIR/cluster-token
install() { # install <vm> <ip> <tham số server>
  local cmd="sudo sh -c 'umask 077 && mkdir -p $TOKEN_DIR && cat > $TOKEN_FILE && chmod 600 $TOKEN_FILE' \
&& curl -sfL https://get.k3s.io | sudo INSTALL_K3S_VERSION='$K3S_VERSION' K3S_TOKEN_FILE=$TOKEN_FILE \
sh -s - server $3 --disable servicelb --node-ip $2 --tls-san $2 --write-kubeconfig-mode 600 \
--kube-controller-manager-arg=node-monitor-grace-period=20s"
  if [ "${DRY_RUN:-}" = 1 ]; then echo "[dry-run] $1: $cmd"; else printf '%s' "$token" | "$ROOT/gcp/ssh.sh" "$1" "$cmd"; fi
}
install cinema-node-1 10.10.0.11 "--cluster-init"
for n in 2 3; do
  install "cinema-node-$n" "10.10.0.1$n" "--server https://10.10.0.11:6443"
done
echo "k3s đã cài; chạy gcp/kubeconfig.sh rồi gcp/tunnel.sh"
