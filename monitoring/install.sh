#!/usr/bin/env bash
# Cài Alloy (DaemonSet) + kube-state-metrics vào namespace monitoring của cụm GCP.
# LIGHT=1: bản nhẹ (không log, scrape 60 s) cho E3; chạy lại không LIGHT để trả về bình thường.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
source "$ROOT/versions.env"
CTX=${KUBE_CONTEXT:-cinema-gcp}
D="$ROOT/monitoring"
CONFIG="$D/config.alloy"
if [ "${LIGHT:-0}" = 1 ]; then
  CONFIG=$(mktemp); trap 'rm -f "$CONFIG"' EXIT
  "$D/light-config.sh" > "$CONFIG"
fi
helm repo add grafana https://grafana.github.io/helm-charts >/dev/null 2>&1 || true
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts >/dev/null 2>&1 || true
helm repo update grafana prometheus-community >/dev/null
helm upgrade --install kube-state-metrics prometheus-community/kube-state-metrics --kube-context "$CTX" \
  --version "$KSM_CHART_VERSION" -n monitoring --create-namespace -f "$D/ksm-values.yaml" --wait
helm upgrade --install alloy grafana/alloy --kube-context "$CTX" \
  --version "$ALLOY_CHART_VERSION" -n monitoring -f "$D/alloy-values.yaml" --set-file alloy.configMap.content="$CONFIG" --wait
echo "giám sát trong cụm đã cài$([ "${LIGHT:-0}" = 1 ] && echo ' (bản nhẹ)') (đẩy về VM4 10.10.0.20)"
