#!/usr/bin/env bash
# Thành phần hệ thống không được là điểm chết duy nhất: Traefik 3 bản (HelmChartConfig), CoreDNS 3 bản.
set -euo pipefail
source "$(dirname "$0")/config.sh"
kc() { run kubectl --context "$KUBE_CONTEXT" "$@"; }
if [ "${DRY_RUN:-}" = 1 ]; then echo "[dry-run] chép traefik-config.yaml vào /var/lib/rancher/k3s/server/manifests/ của node-1"
else "$ROOT/gcp/ssh.sh" cinema-node-1 "sudo tee /var/lib/rancher/k3s/server/manifests/traefik-config.yaml >/dev/null" < "$ROOT/gcp/manifests/traefik-config.yaml"; fi
# Chỉ vá mục k3s không tự đặt lại lúc khởi động. Vá tolerations thì mỗi lần bật máy CoreDNS bị thay bản mới và dồn nút.
kc -n kube-system patch deployment coredns --type merge -p '{
  "spec": {"replicas": 3, "template": {"spec": {
    "affinity": {"podAntiAffinity": {"preferredDuringSchedulingIgnoredDuringExecution": [{"weight": 100,
      "podAffinityTerm": {"topologyKey": "kubernetes.io/hostname", "labelSelector": {"matchLabels": {"k8s-app": "kube-dns"}}}}]}}}}}}'
kc -n kube-system rollout status deploy/coredns --timeout=180s
# Lúc thay bản, bộ xếp lịch đếm cả pod cũ nên có thể dồn hai bản vào một nút; xóa bản thừa thì bản thay thế phải sang nút trống.
thua() {
  kubectl --context "$KUBE_CONTEXT" -n kube-system get pods -l k8s-app=kube-dns -o json \
    | jq -r '[.items[] | select(.status.phase == "Running" and (.metadata.deletionTimestamp | not))] | group_by(.spec.nodeName)[][1:][].metadata.name'
}
if [ "${DRY_RUN:-}" != 1 ]; then
  t=$(thua)
  if [ -n "$t" ]; then
    for p in $t; do kc -n kube-system delete pod "$p"; done
    kc -n kube-system rollout status deploy/coredns --timeout=180s
    t=$(thua); [ -z "$t" ] || { echo "CoreDNS vẫn dồn hai bản vào một nút: $t" >&2; exit 1; }
  fi
fi
echo "đã cứng hóa Traefik + CoreDNS (Traefik áp lại trong ~1 phút)"
