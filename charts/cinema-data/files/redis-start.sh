#!/bin/sh
# Tìm master hiện tại qua sentinel; không ai biết thì redis-0 làm master, pod khác làm replica của nó.
DOMAIN=cinema.svc.cluster.local
SELF="$(hostname).redis.$DOMAIN"
ask_master() {
  for i in 0 1 2; do
    M=$(timeout 2 redis-cli -h "redis-sentinel-$i.redis-sentinel.$DOMAIN" -p 26379 --raw SENTINEL get-master-addr-by-name cinema 2>/dev/null | head -1)
    if [ -n "$M" ]; then echo "$M"; return; fi
  done
}
peer_alive() {
  for i in 0 1 2; do
    H="redis-$i.redis.$DOMAIN"
    [ "$H" = "$SELF" ] && continue
    timeout 2 redis-cli -h "$H" --raw ROLE >/dev/null 2>&1 && return 0
  done
  return 1
}
MASTER=$(ask_master)
# Master cũ quay lại trước down-after (5 s) thì sentinel chưa failover: lên master lúc này là master rỗng,
# replica đồng bộ lại từ bản rỗng. Còn redis khác sống (không phải cụm mới) ⇒ chờ sentinel chọn master mới.
if [ "$MASTER" = "$SELF" ] && peer_alive; then
  end=$(( $(date +%s) + ${WAIT_S:-30} ))
  while [ "$MASTER" = "$SELF" ] && [ "$(date +%s)" -lt "$end" ]; do
    sleep "${STEP_S:-2}"
    M=$(ask_master); [ -n "$M" ] && MASTER=$M
  done
  [ "$MASTER" = "$SELF" ] && echo "sentinel vẫn chọn $SELF sau ${WAIT_S:-30}s — lên master" >&2
fi
if [ -z "$MASTER" ] && [ "$(hostname)" != "redis-0" ]; then MASTER="redis-0.redis.$DOMAIN"; fi
set -- --save "" --appendonly no --replica-announce-ip "$SELF" --maxmemory 96mb --maxmemory-policy allkeys-lru
if [ -n "$MASTER" ] && [ "$MASTER" != "$SELF" ]; then set -- "$@" --replicaof "$MASTER" 6379; fi
exec redis-server "$@"
