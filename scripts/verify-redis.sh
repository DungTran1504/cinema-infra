#!/usr/bin/env bash
# Kiểm Redis Sentinel: đồng thuận master, sao chép, đổi master khi mất pod, khởi động lạnh toàn bộ.
# Đối số tùy chọn: "quick" chỉ chạy bước (a)(b) (dùng sau E9).
set -euo pipefail
kubectl() { command kubectl --context "${KUBE_CONTEXT:-k3d-cinema}" "$@"; }
NS=cinema
D=cinema.svc.cluster.local
fail() { echo "FAIL: $*" >&2; exit 1; }
rcli() { kubectl -n $NS exec "$1" -c "$2" -- redis-cli "${@:3}"; }
sentinel_master() { rcli "redis-sentinel-$1" sentinel -p 26379 --raw SENTINEL get-master-addr-by-name cinema 2>/dev/null | head -1; }
agreed_master() {
  local a b c; a=$(sentinel_master 0); b=$(sentinel_master 1); c=$(sentinel_master 2)
  [ -n "$a" ] && [ "$a" = "$b" ] && [ "$b" = "$c" ] && echo "$a"
}
wait_ready() {
  kubectl -n $NS rollout status sts/redis --timeout=180s >/dev/null
  kubectl -n $NS rollout status sts/redis-sentinel --timeout=180s >/dev/null
}
masters_count() {
  local n=0
  for i in 0 1 2; do [ "$(rcli redis-$i redis --raw ROLE 2>/dev/null | head -1)" = master ] && n=$((n + 1)); done
  echo $n
}

# (a)(b) 6 pod sẵn sàng, 3 sentinel cùng chỉ một master
wait_ready
M=$(agreed_master) || fail "sentinel không đồng thuận master"
echo "master: $M"
[ "${1:-}" = quick ] && { echo PASS; exit 0; }

# (c) ghi trên master, đọc được trên replica
MP=${M%%.*}
rcli "$MP" redis SET probe "$$" >/dev/null
for i in 0 1 2; do
  [ "redis-$i" = "$MP" ] && continue
  ok=0
  for _ in $(seq 1 10); do [ "$(rcli redis-$i redis --raw GET probe)" = "$$" ] && ok=1 && break; sleep 0.5; done
  [ $ok = 1 ] || fail "redis-$i chưa nhận bản sao"
done

# (d) xóa pod master ⇒ ≤30s có master mới, pod cũ quay lại làm replica
start=$(date +%s)
kubectl -n $NS delete pod "$MP" --wait=false >/dev/null
NEW=""
while [ $(($(date +%s) - start)) -lt 30 ]; do
  NEW=$(agreed_master || true)
  [ -n "$NEW" ] && [ "$NEW" != "$M" ] && break
  sleep 1
done
[ -n "$NEW" ] && [ "$NEW" != "$M" ] || fail "không đổi master trong 30 giây"
echo "đổi master sau $(($(date +%s) - start)) giây: $NEW"
wait_ready
[ "$(rcli "$MP" redis --raw ROLE | head -1)" = slave ] || fail "$MP không quay lại làm replica"

# (e) tắt hết rồi bật lại ⇒ ≤60s đúng một master, sentinel đồng thuận
kubectl -n $NS scale sts redis redis-sentinel --replicas=0 >/dev/null
kubectl -n $NS wait --for=delete pod -l 'app.kubernetes.io/name in (redis,redis-sentinel)' --timeout=120s >/dev/null || true
kubectl -n $NS scale sts redis redis-sentinel --replicas=3 >/dev/null
start=$(date +%s)
wait_ready
while [ $(($(date +%s) - start)) -lt 60 ]; do
  if [ "$(masters_count)" = 1 ] && agreed_master >/dev/null; then break; fi
  sleep 2
done
[ "$(masters_count)" = 1 ] || fail "khởi động lạnh: $(masters_count) master"
agreed_master >/dev/null || fail "khởi động lạnh: sentinel không đồng thuận"
echo "khởi động lạnh: một master sau $(($(date +%s) - start)) giây"
echo PASS
