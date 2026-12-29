#!/usr/bin/env bash
# Lấy kubeconfig từ node-1, trỏ về đường hầm IAP localhost:16443, đổi tên thành cinema-gcp và gộp vào ~/.kube/config.
set -euo pipefail
source "$(dirname "$0")/config.sh"
if [ "${DRY_RUN:-}" = 1 ]; then echo "[dry-run] lấy k3s.yaml từ node-1, gộp context cinema-gcp vào ~/.kube/config"; exit 0; fi
umask 077
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
"$ROOT/gcp/ssh.sh" cinema-node-1 "sudo cat /etc/rancher/k3s/k3s.yaml" > "$TMP/k3s.yaml"
sed -e 's#https://127.0.0.1:6443#https://localhost:16443#' -e 's/: default$/: cinema-gcp/' "$TMP/k3s.yaml" > "$TMP/gcp.yaml"
mkdir -p ~/.kube
if [ -f ~/.kube/config ]; then
  cp ~/.kube/config ~/.kube/config.bak-cinema
  # Khi gộp, file đầu thắng ⇒ xoá bản cinema-gcp cũ (cụm dựng lại có CA/chứng chỉ mới).
  for kind in context cluster user; do
    kubectl --kubeconfig ~/.kube/config config "delete-$kind" cinema-gcp >/dev/null 2>&1 || true
  done
fi
KUBECONFIG=~/.kube/config:"$TMP/gcp.yaml" kubectl config view --flatten > "$TMP/merged"
mv "$TMP/merged" ~/.kube/config
echo "đã thêm context cinema-gcp (bản cũ: ~/.kube/config.bak-cinema); không đổi context đang dùng"
