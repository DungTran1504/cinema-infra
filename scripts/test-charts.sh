#!/usr/bin/env bash
# Kiểm bản render các chart của cinema-infra. In OK/SAI; có SAI thì exit 1.
set -u
ROOT=$(cd "$(dirname "$0")/.." && pwd)
fail=0
check() { if eval "$2"; then echo "OK   $1"; else echo "SAI  $1"; fail=1; fi; }
DK=$(helm template cinema-data "$ROOT/charts/cinema-data" -f "$ROOT/charts/cinema-data/values-k3d.yaml" 2>&1)
DG=$(helm template cinema-data "$ROOT/charts/cinema-data" -f "$ROOT/charts/cinema-data/values-gcp.yaml" --set-string postgres.backup.destinationPath=gs://kho-thu/cinema-pg 2>&1)
DT=$(helm template cinema-data "$ROOT/charts/cinema-data" -f "$ROOT/charts/cinema-data/values-gcp.yaml" 2>&1); rt=$?
E=$(helm template cinema-edge "$ROOT/charts/cinema-edge" 2>&1)

check "cinema-data k3d: Postgres 3 bản, ổ 2Gi, không sao lưu" 'grep -q "instances: 3" <<< "$DK" && grep -q "size: 2Gi" <<< "$DK" && ! grep -q barmanObjectStore <<< "$DK" && ! grep -q "kind: ScheduledBackup" <<< "$DK"'
check "cinema-data: Redis có sidecar redis-exporter" 'grep -q "name: redis-exporter" <<< "$DK"'
check "cinema-data gcp: ổ 10Gi" 'grep -q "size: 10Gi" <<< "$DG"'
check "cinema-data gcp: WAL + base backup lên Google Cloud Storage, xác thực bằng tài khoản của VM (không khóa)" 'grep -A4 "barmanObjectStore:" <<< "$DG" | grep -q "destinationPath: gs://kho-thu/cinema-pg$" && grep -A1 "googleCredentials:" <<< "$DG" | grep -q "gkeEnvironment: true" && ! grep -qE "s3Credentials|endpointURL|AWS_" <<< "$DG"'
check "cinema-data gcp: quên truyền kho sao lưu ⇒ helm dừng" '[ $rt != 0 ] && grep -q "postgres.backup.destinationPath" <<< "$DT"'
check "cinema-data gcp: giữ 7 ngày" 'grep -q "retentionPolicy: \"7d\"" <<< "$DG"'
check "cinema-data gcp: ScheduledBackup 02:00 giờ VN (19:00 UTC)" 'grep -q "kind: ScheduledBackup" <<< "$DG" && grep -q "schedule: \"0 0 19 \* \* \*\"" <<< "$DG"'
check "cinema-data gcp: ScheduledBackup chụp một bản ngay khi tạo (immediate)" 'grep -q "immediate: true" <<< "$DG"'
check "cinema-data: pod Postgres cho Alloy thu metric cổng 9187" 'grep -q "inheritedMetadata:" <<< "$DK" && grep -q "prometheus.io/port: \"9187\"" <<< "$DK"'
check "cinema-edge: cloudflared 3 bản, token từ secret" 'grep -q "replicas: 3" <<< "$E" && grep -q "name: cloudflared-token" <<< "$E"'
# Digest image ghi ở cả values chart lẫn versions.env ⇒ test bắt lệch khi chỉ sửa một nơi.
imgs=$(printf '%s\n' "$DK" "$DG" "$E" | sed -nE 's/^[[:space:]]*(- )?(image|imageName):[[:space:]]*"?([^"[:space:]]+)"?[[:space:]]*$/\3/p' | sort -u)
pinned=$(grep '_IMAGE=' "$ROOT/versions.env" | cut -d= -f2-)
check "mọi image trong chart trùng một *_IMAGE của versions.env (kể cả digest)" '[ "$(wc -l <<< "$imgs")" -ge 4 ] && ! while read -r i; do grep -qxF "$i" <<< "$pinned" || echo "$i"; done <<< "$imgs" | grep -q .'
exit $fail
