#!/usr/bin/env bash
# Kiểm công cụ cần cho k3d/Helm/thí nghiệm, bản Helm ghim và RAM Docker.
set -u
missing=0
for t in docker k3d kubectl helm k6 actionlint jq openssl; do
  if command -v "$t" >/dev/null 2>&1; then
    case $t in
      docker) v=$(docker --version) ;;
      k3d) v=$(k3d version | head -1) ;;
      kubectl) v=$(kubectl version --client 2>/dev/null | head -1) ;;
      helm) v=$(helm version --short) ;;
      k6) v=$(k6 version | head -1) ;;
      actionlint) v=$(actionlint -version | head -1) ;;
      jq) v=$(jq --version) ;;
      openssl) v=$(openssl version) ;;
    esac
    printf '%-11s %s\n' "$t" "$v"
  else
    echo "THIẾU: $t"; missing=1
  fi
done
source "$(dirname "$0")/../versions.env"
if command -v helm >/dev/null 2>&1; then
  hv=$(helm version --short | cut -d+ -f1)
  [ "$hv" = "$HELM_VERSION" ] || { echo "HELM $hv ≠ bản ghim $HELM_VERSION"; missing=1; }
fi
mem=$(docker info --format '{{.MemTotal}}' 2>/dev/null || echo 0)
if [ "$mem" -lt $((12 * 1024 * 1024 * 1024 - 512 * 1024 * 1024)) ]; then
  echo "DOCKER RAM < 12 GB ($((mem / 1024 / 1024)) MiB)"; missing=1
fi
exit $missing
