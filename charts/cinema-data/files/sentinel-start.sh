#!/bin/sh
# Hỏi sentinel khác, rồi hỏi ROLE từng redis, cuối cùng mặc định redis-0.
DOMAIN=cinema.svc.cluster.local
MASTER=""
for i in 0 1 2; do
  [ "$(hostname)" = "redis-sentinel-$i" ] && continue
  M=$(timeout 2 redis-cli -h "redis-sentinel-$i.redis-sentinel.$DOMAIN" -p 26379 --raw SENTINEL get-master-addr-by-name cinema 2>/dev/null | head -1)
  if [ -n "$M" ]; then MASTER=$M; break; fi
done
if [ -z "$MASTER" ]; then
  for i in 0 1 2; do
    H="redis-$i.redis.$DOMAIN"
    if [ "$(timeout 2 redis-cli -h "$H" --raw ROLE 2>/dev/null | head -1)" = "master" ]; then MASTER=$H; break; fi
  done
fi
[ -z "$MASTER" ] && MASTER="redis-0.redis.$DOMAIN"
# resolve-hostnames: tên master chưa có trong DNS (pod đang tạo lại) thì sentinel thoát lỗi ⇒ chờ tối đa ~60 s.
n=0
until nslookup "$MASTER" >/dev/null 2>&1 || [ $n -ge 30 ]; do n=$((n + 1)); sleep "${STEP_S:-2}"; done
CONF=${CONF:-/data/sentinel.conf}
cat > "$CONF" <<EOF_CONF
port 26379
sentinel resolve-hostnames yes
sentinel announce-hostnames yes
sentinel announce-ip $(hostname).redis-sentinel.$DOMAIN
sentinel monitor cinema $MASTER 6379 2
sentinel down-after-milliseconds cinema 5000
sentinel failover-timeout cinema 15000
sentinel parallel-syncs cinema 1
EOF_CONF
exec redis-server "$CONF" --sentinel
