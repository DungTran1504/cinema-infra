#!/usr/bin/env bash
# apply-secrets.sh <env-file> — tạo/cập nhật Secret trong namespace cinema (chạy lại bao nhiêu lần cũng được).
# Mỗi dòng "SECRET.KEY=value"; value bắt đầu bằng @ là file (tương đối với env-file); "SECRET.@type=<type>" đặt kiểu.
set -euo pipefail
kubectl() { command kubectl --context "${KUBE_CONTEXT:-k3d-cinema}" "$@"; }
env_file=${1:?env-file}
ns=${NS:-cinema}
base=$(cd "$(dirname "$env_file")" && pwd)
kubectl create namespace "$ns" --dry-run=client -o yaml | kubectl apply -f - >/dev/null
# Tên bắt đầu bằng "_" chỉ dùng trên máy quản trị (vd token k3s), không đẩy vào cụm.
names=$(grep -v '^\s*#' "$env_file" | grep '=' | cut -d. -f1 | grep -v '^_' | sort -u)
for name in $names; do
  type=$(grep "^$name\.@type=" "$env_file" | head -1 | cut -d= -f2- || true)
  args=()
  while IFS= read -r line; do
    key=${line#"$name".}; key=${key%%=*}; val=${line#*=}
    [ "$key" = "@type" ] && continue
    if [ "${val#@}" != "$val" ]; then args+=("--from-file=$key=$base/${val#@}"); else args+=("--from-literal=$key=$val"); fi
  done < <(grep "^$name\." "$env_file")
  kubectl create secret generic "$name" -n "$ns" ${type:+--type="$type"} "${args[@]}" --dry-run=client -o yaml \
    | kubectl apply -f - >/dev/null
  echo "đã áp $name"
done
