#!/usr/bin/env bash
# Người dùng chạy: GHCR_USER=… GHCR_TOKEN=… scripts/ghcr-secret.sh (token classic, chỉ read:packages).
# Token đi qua file tạm quyền 600, không lên tham số dòng lệnh.
set -euo pipefail
kubectl() { command kubectl --context "${KUBE_CONTEXT:-k3d-cinema}" "$@"; }
: "${GHCR_USER:?cần GHCR_USER}" "${GHCR_TOKEN:?cần GHCR_TOKEN}"
umask 077
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
auth=$(printf '%s:%s' "$GHCR_USER" "$GHCR_TOKEN" | base64)
jq -n --arg u "$GHCR_USER" --arg p "$GHCR_TOKEN" --arg a "$auth" \
  '{auths: {"ghcr.io": {username: $u, password: $p, auth: $a}}}' > "$TMP/config.json"
kubectl create secret generic ghcr-pull -n cinema --type=kubernetes.io/dockerconfigjson \
  --from-file=.dockerconfigjson="$TMP/config.json" --dry-run=client -o yaml | kubectl apply -f -
