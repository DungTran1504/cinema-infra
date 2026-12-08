#!/usr/bin/env bash
# Test redis-start.sh / sentinel-start.sh với redis-cli, hostname, nslookup giả (không cần cụm).
set -u
F=$(cd "$(dirname "$0")/../charts/cinema-data/files" && pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
D=cinema.svc.cluster.local
mkdir -p "$T/bin"
cat > "$T/bin/hostname" <<'S'
#!/bin/sh
echo "$FAKE_HOST"
S
cat > "$T/bin/timeout" <<'S'
#!/bin/sh
shift; exec "$@"
S
# redis-cli giả: sentinel trả $ST/master-<k> với k lớn nhất ≤ số lần đã hỏi; ROLE theo $T/role-<host>.
cat > "$T/bin/redis-cli" <<'S'
#!/bin/sh
host=$2
case "$*" in
  *get-master-addr-by-name*)
    n=$(cat "$ST/calls" 2>/dev/null || echo 0); n=$((n + 1)); echo $n > "$ST/calls"
    k=$n; while [ $k -gt 0 ] && [ ! -f "$ST/master-$k" ]; do k=$((k - 1)); done
    [ $k -gt 0 ] && cat "$ST/master-$k" ;;
  *ROLE*) [ -f "$ST/role-$host" ] && cat "$ST/role-$host" || exit 1 ;;
esac
S
cat > "$T/bin/redis-server" <<'S'
#!/bin/sh
echo "ARGS $*"
S
cat > "$T/bin/nslookup" <<'S'
#!/bin/sh
n=$(cat "$ST/ns" 2>/dev/null || echo 0); n=$((n + 1)); echo $n > "$ST/ns"
[ "$n" -gt "${NS_FAILS:-0}" ]
S
chmod +x "$T/bin"/*
fail=0
want() { if eval "$2"; then echo "OK   $1"; else echo "SAI  $1"; echo "$3" | sed 's/^/     /'; fail=1; fi; }
fresh() { ST=$(mktemp -d "$T/st.XXXX"); export ST; }
redis() { PATH="$T/bin:$PATH" FAKE_HOST=$1 WAIT_S=${WAIT_S:-6} STEP_S=0.2 sh "$F/redis-start.sh" 2>&1; }

# Master cũ khởi động lại nhanh: sentinel còn trả chính nó, replica còn sống ⇒ chờ failover rồi làm replica.
fresh; echo "redis-0.redis.$D" > "$ST/master-1"; echo "redis-1.redis.$D" > "$ST/master-4"
echo slave > "$ST/role-redis-1.redis.$D"
out=$(redis redis-0)
want "master cũ quay lại nhanh ⇒ chờ failover, làm replica của master mới" 'grep -q -- "--replicaof redis-1.redis.$D 6379" <<< "$out"' "$out"

# Cụm mới: sentinel mặc định redis-0, chưa pod nào khác ⇒ lên master ngay, không chờ.
fresh; echo "redis-0.redis.$D" > "$ST/master-1"
out=$(WAIT_S=30 redis redis-0)
want "cụm mới ⇒ redis-0 lên master ngay" '! grep -q -- "--replicaof" <<< "$out" && [ "$(cat "$ST/calls")" -le 3 ]' "$out; calls=$(cat "$ST/calls")"

# Hết thời gian chờ mà sentinel vẫn trả chính nó ⇒ lên master (không treo mãi).
fresh; echo "redis-0.redis.$D" > "$ST/master-1"; echo slave > "$ST/role-redis-2.redis.$D"
out=$(WAIT_S=1 redis redis-0)
want "chờ quá WAIT_S ⇒ lên master" 'grep -q "^ARGS" <<< "$out" && ! grep -q -- "--replicaof" <<< "$out"' "$out"

# Bình thường: sentinel trả master khác ⇒ làm replica ngay.
fresh; echo "redis-2.redis.$D" > "$ST/master-1"
out=$(redis redis-1)
want "sentinel trả master khác ⇒ replica" 'grep -q -- "--replicaof redis-2.redis.$D 6379" <<< "$out"' "$out"

# Sentinel: chờ tên master phân giải được rồi mới chạy (resolve-hostnames lỗi thì sentinel chết).
fresh; echo "redis-1.redis.$D" > "$ST/master-1"
out=$(PATH="$T/bin:$PATH" FAKE_HOST=redis-sentinel-0 NS_FAILS=2 STEP_S=0.1 CONF="$ST/sentinel.conf" sh "$F/sentinel-start.sh" 2>&1)
want "sentinel chờ DNS của master rồi mới chạy" '[ "$(cat "$ST/ns" 2>/dev/null)" = 3 ] && grep -q "sentinel monitor cinema redis-1.redis.$D 6379 2" "$ST/sentinel.conf" && grep -q "^ARGS" <<< "$out"' "$out; ns=$(cat "$ST/ns" 2>/dev/null)"
exit $fail
