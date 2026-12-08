#!/usr/bin/env bash
# Áp bí mật hai lần (phải không lỗi), rồi đọc lại từng khóa trong cụm và so với file env.
set -euo pipefail
kubectl() { command kubectl --context "${KUBE_CONTEXT:-k3d-cinema}" "$@"; }
ROOT=$(cd "$(dirname "$0")/.." && pwd)
ENV=${1:-$ROOT/secrets/k3d.env}
base=$(cd "$(dirname "$ENV")" && pwd)
"$ROOT/scripts/apply-secrets.sh" "$ENV" >/dev/null
"$ROOT/scripts/apply-secrets.sh" "$ENV" >/dev/null
fail=0
while IFS= read -r line; do
  case $line in ''|\#*) continue ;; esac
  name=${line%%.*}; rest=${line#*.}; key=${rest%%=*}; val=${rest#*=}
  if [ "$key" = "@type" ]; then
    got=$(kubectl -n cinema get secret "$name" -o jsonpath='{.type}')
    [ "$got" = "$val" ] || { echo "SAI kiểu $name: $got"; fail=1; }
    continue
  fi
  want=$val
  [ "${val#@}" != "$val" ] && want=$(cat "$base/${val#@}")
  esc=${key//./\\.}
  got=$(kubectl -n cinema get secret "$name" -o jsonpath="{.data.$esc}" | base64 -d)
  [ "$got" = "$want" ] || { echo "SAI $name.$key"; fail=1; }
done < "$ENV"
[ $fail = 0 ] && echo PASS
exit $fail
