#!/usr/bin/env bash
# set-domain.sh <domain> — thay DOMAIN trong values GCP của cinema-be (một lần, trước khi deploy lên GCP).
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
domain=${1:?tên miền, vd: rapviet.vn}
case $domain in *[!a-z0-9.-]*|.*|*.) echo "tên miền không hợp lệ: $domain"; exit 2 ;; esac
for f in "$ROOT"/../cinema-be/deploy/values/gcp/*.yaml; do
  grep -q 'DOMAIN' "$f" || continue
  sed -i '' "s/DOMAIN/$domain/g" "$f"; echo "đã sửa $(basename "$f")"
done
