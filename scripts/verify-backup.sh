#!/usr/bin/env bash
# Sao lưu Postgres còn chạy: WAL đang đẩy lên kho và có base backup hoàn tất trong 26 giờ gần nhất.
set -euo pipefail
kubectl() { command kubectl --context "${KUBE_CONTEXT:-cinema-gcp}" "$@"; }
fail() { echo "FAIL: $*" >&2; exit 1; }
[ "$(kubectl -n cinema get clusters.postgresql.cnpg.io cinema-pg -o json | jq -r '.status.conditions[]? | select(.type == "ContinuousArchiving") | .status')" = True ] \
  || fail "WAL không đẩy được lên object store (ContinuousArchiving ≠ True)"
since=$(date -u -v-26H +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date -u -d '26 hours ago' +%Y-%m-%dT%H:%M:%SZ)
# Tên đầy đủ: "backups"/"cluster" rút gọn có thể trúng CRD khác (vd Velero).
n=$(kubectl -n cinema get backups.postgresql.cnpg.io -o json | jq --arg s "$since" '[.items[] | select(.status.phase == "completed" and .status.stoppedAt >= $s)] | length')
[ "$n" -ge 1 ] || fail "không có base backup hoàn tất từ $since"
echo "PASS ($n bản sao lưu hoàn tất trong 26 giờ)"
