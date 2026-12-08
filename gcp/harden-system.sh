#!/usr/bin/env bash
# Thành phần hệ thống không được là điểm chết duy nhất: Traefik 3 bản (HelmChartConfig), CoreDNS 3 bản.
set -euo pipefail
source "$(dirname "$0")/config.sh"
kc() { run kubectl --context "$KUBE_CONTEXT" "$@"; }
if [ "${DRY_RUN:-}" = 1 ]; then echo "[dry-run] chép traefik-config.yaml vào /var/lib/rancher/k3s/server/manifests/ của node-1"
else "$ROOT/gcp/ssh.sh" cinema-node-1 "sudo tee /var/lib/rancher/k3s/server/manifests/traefik-config.yaml >/dev/null" < "$ROOT/gcp/manifests/traefik-config.yaml"; fi
kc -n kube-system patch deployment coredns --type merge -p '{
  "spec": {"replicas": 3, "template": {"spec": {
    "affinity": {"podAntiAffinity": {"preferredDuringSchedulingIgnoredDuringExecution": [{"weight": 100,
      "podAffinityTerm": {"topologyKey": "kubernetes.io/hostname", "labelSelector": {"matchLabels": {"k8s-app": "kube-dns"}}}}]}},
    "tolerations": [
      {"key": "CriticalAddonsOnly", "operator": "Exists"},
      {"key": "node.kubernetes.io/not-ready", "operator": "Exists", "effect": "NoExecute", "tolerationSeconds": 30},
      {"key": "node.kubernetes.io/unreachable", "operator": "Exists", "effect": "NoExecute", "tolerationSeconds": 30}]}}}}'
kc -n kube-system rollout status deploy/coredns --timeout=180s
echo "đã cứng hóa Traefik + CoreDNS (Traefik áp lại trong ~1 phút)"
