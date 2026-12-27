#!/usr/bin/env bash
# Kiểm cụm GCP: 3 nút control-plane+etcd Ready, Traefik và CoreDNS mỗi nút một bản, NodePort 30080 trả lời từ VM4,
# đồng hồ ba nút đã đồng bộ và lệch nhau dưới 1 giây.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
kubectl() { command kubectl --context "${KUBE_CONTEXT:-cinema-gcp}" "$@"; }
fail() { echo "FAIL: $*" >&2; exit 1; }

nodes=$(kubectl get nodes -o json)
[ "$(jq '[.items[] | select(.metadata.name | startswith("cinema-node-"))] | length' <<< "$nodes")" = 3 ] || fail "không đủ 3 nút cinema-node-* (sai cụm?)"
[ "$(jq '[.items[] | select(.status.conditions[] | select(.type == "Ready" and .status == "True"))] | length' <<< "$nodes")" = 3 ] || fail "có nút chưa Ready"
[ "$(jq '[.items[] | select(.metadata.labels["node-role.kubernetes.io/etcd"] == "true")] | length' <<< "$nodes")" = 3 ] || fail "không đủ 3 nút etcd"

spread() { # spread <nhãn> → số nút khác nhau đang chạy pod Ready
  kubectl -n kube-system get pods -l "$1" -o json \
    | jq '[.items[] | select(.status.conditions[]? | select(.type == "Ready" and .status == "True")) | .spec.nodeName] | unique | length'
}
[ "$(spread app.kubernetes.io/name=traefik)" = 3 ] || fail "Traefik không trải đủ 3 nút"
[ "$(spread k8s-app=kube-dns)" = 3 ] || fail "CoreDNS không trải đủ 3 nút"

# Lời gọi nội bộ cũ hơn 4 giây bị từ chối ⇒ đồng hồ các nút phải khớp.
# Mỗi nút in giờ ngay trước khi trả lời, máy này ghi giờ lúc dòng đó về: độ trễ bắt tay SSH không tính vào.
clocks=""
for n in cinema-node-1 cinema-node-2 cinema-node-3; do
  line=$("$ROOT/gcp/ssh.sh" "$n" 's=$(timedatectl show -p NTPSynchronized --value); echo "$s $(date +%s.%N)"' </dev/null \
    | while IFS= read -r l; do case $l in ("yes "*|"no "*) echo "$l $(jq -n now)" ;; esac; done) \
    || fail "$n: không SSH được để đọc đồng hồ"
  [ -n "$line" ] || fail "$n: không đọc được đồng hồ"
  read -r synced remote here <<< "$line"
  [ "$synced" = yes ] || fail "$n: đồng hồ chưa đồng bộ (NTPSynchronized=$synced)"
  clocks+="$n $(jq -n "$remote - $here")"$'\n'
done
skew=$(jq -Rrn '[inputs | select(length > 0) | split(" ") | {n: .[0], o: (.[1] | tonumber)}] | sort_by(.o)
  | .[1].o as $mid | (.[-1].o - .[0].o) as $spread
  | if $spread < 1 then empty
    else "đồng hồ lệch nhau \($spread * 10 | round / 10) giây, lệch nhất: \(max_by((.o - $mid) | fabs).n)" end' <<< "$clocks")
[ -z "$skew" ] || fail "$skew"
echo "đồng hồ ba nút khớp"
for ip in 10.10.0.11 10.10.0.12 10.10.0.13; do
  code=$("$ROOT/gcp/ssh.sh" cinema-ops "curl -s -o /dev/null -w '%{http_code}' http://$ip:30080/" | tail -1) \
    || fail "không gọi được $ip:30080 từ cinema-ops (VM4 đang tắt?)"
  [ "$code" = 404 ] || fail "NodePort $ip:30080 trả $code (mong 404 của Traefik)"
done
echo PASS
