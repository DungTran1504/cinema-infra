#!/usr/bin/env bash
# Kiểm cụm GCP: 3 nút control-plane+etcd Ready, Traefik và CoreDNS mỗi nút một bản, NodePort 30080 trả lời từ VM4.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
kubectl() { command kubectl --context "${KUBE_CONTEXT:-cinema-gcp}" "$@"; }
fail() { echo "FAIL: $*" >&2; exit 1; }

nodes=$(kubectl get nodes -o json)
[ "$(jq '[.items[] | select(.metadata.name | startswith("cinema-node-"))] | length' <<< "$nodes")" = 3 ] || fail "không đủ 3 nút cinema-node-* (sai cụm?)"
[ "$(jq '[.items[] | select(.status.conditions[] | select(.type == "Ready" and .status == "True"))] | length' <<< "$nodes")" = 3 ] || fail "có nút chưa Ready"
[ "$(jq '[.items[] | select(.metadata.labels["node-role.kubernetes.io/etcd"] == "true")] | length' <<< "$nodes")" = 3 ] || fail "không đủ 3 nút etcd"

spread() { # spread <nhãn> → số nút khác nhau đang chạy pod Ready
  kubectl -n kube-system get pods -l "$1" -o json \
    | jq '[.items[] | select(.status.conditions[]? | select(.type == "Ready" and .status == "True")) | .spec.nodeName] | unique | length'
}
[ "$(spread app.kubernetes.io/name=traefik)" = 3 ] || fail "Traefik không trải đủ 3 nút"
[ "$(spread k8s-app=kube-dns)" = 3 ] || fail "CoreDNS không trải đủ 3 nút"

for ip in 10.10.0.11 10.10.0.12 10.10.0.13; do
  code=$("$ROOT/gcp/ssh.sh" cinema-ops "curl -s -o /dev/null -w '%{http_code}' http://$ip:30080/" | tail -1)
  [ "$code" = 404 ] || fail "NodePort $ip:30080 trả $code (mong 404 của Traefik)"
done
echo PASS
