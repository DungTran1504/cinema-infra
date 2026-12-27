#!/usr/bin/env bash
# set-domain.sh <domain> — thay DOMAIN trong values GCP của cinema-be và cinema-fe (một lần, trước khi deploy lên GCP).
set -euo pipefail
# bash 3.2 với locale en_US coi [a-z] gồm cả chữ hoa.
export LC_ALL=C
ROOT=$(cd "$(dirname "$0")/.." && pwd)
domain=${1:?tên miền, vd: rapviet.vn}
case $domain in *[!a-z0-9.-]*|.*|*.) echo "tên miền không hợp lệ: $domain"; exit 2 ;; esac
dirs=("$ROOT/../cinema-be/deploy/values/gcp" "$ROOT/../cinema-fe/deploy/values/gcp")
# Kiểm đủ cả hai repo trước khi sửa file đầu tiên.
for d in "${dirs[@]}"; do
  ls "$d"/*.yaml >/dev/null 2>&1 || { echo "không có values ở $d; chưa sửa file nào"; exit 1; }
done
tmp=$(mktemp); trap 'rm -f "$tmp"' EXIT
for d in "${dirs[@]}"; do
  for f in "$d"/*.yaml; do
    grep -q 'DOMAIN' "$f" || continue
    # Không dùng sed -i: BSD và GNU khác cú pháp.
    sed "s/DOMAIN/$domain/g" "$f" > "$tmp"; cat "$tmp" > "$f"
    echo "đã sửa ${f#"$ROOT"/../}"
  done
done

# Values đã điền từ lần trước thì không còn chữ DOMAIN để thay ⇒ kiểm lại tên đang nằm trong values.
for f in "${dirs[0]}/core-api.yaml" "${dirs[1]}/cinema-admin.yaml"; do
  co=$(sed 's/#.*//' "$f" | grep -o 'admin\.[A-Za-z0-9.-]*' | head -1 | sed 's/^admin\.//' || true)
  [ "$co" = "$domain" ] || {
    echo "${f#"$ROOT"/../} đang mang tên '$co', không phải '$domain'."
    echo "Làm lại: git -C ../cinema-be checkout -- deploy/values/gcp; git -C ../cinema-fe checkout -- deploy/values/gcp; rồi chạy lại lệnh này (đã merge thì sửa tay qua PR)."
    exit 1
  }
done
