#!/usr/bin/env bash
# Gắn IP đang có của LB và các server k3d thành IP cố định. Không gắn thì Docker khởi động lại cấp IP theo thứ tự container lên:
# LB có thể chiếm IP cũ của một server ⇒ server đó rớt khỏi etcd ("not a member of the etcd cluster").
set -euo pipefail
CLUSTER=${CLUSTER:-cinema}
NET=k3d-$CLUSTER
fmt="{{index .Config.Labels \"k3d.role\"}} {{(index .NetworkSettings.Networks \"$NET\").IPAddress}} {{with (index .NetworkSettings.Networks \"$NET\").IPAMConfig}}{{.IPv4Address}}{{end}}"

pin() {
  local c=$1 role=$2 ip=$3
  docker stop "$c" >/dev/null
  docker network disconnect "$NET" "$c"
  docker network connect --ip "$ip" "$NET" "$c"
  docker start "$c" >/dev/null
  # Server phải vào lại etcd trước khi dừng server kế tiếp, để etcd luôn còn đa số.
  if [ "$role" = server ]; then
    local deadline=$(($(date +%s) + 180))
    until [ "$(docker exec "$c" kubectl get --raw /readyz 2>/dev/null)" = ok ]; do
      [ "$(date +%s)" -lt "$deadline" ] || { echo "$c chưa sẵn sàng sau 180 giây" >&2; exit 1; }
      sleep 3
    done
  fi
  echo "$c: cố định $ip"
}

lb=() servers=()
for c in $(docker ps -a --filter "label=k3d.cluster=$CLUSTER" --format '{{.Names}}' | sort); do
  read -r role ip pinned <<< "$(docker inspect "$c" --format "$fmt")"
  case "$role" in loadbalancer | server) ;; *) continue ;; esac
  if [ -n "${pinned:-}" ]; then echo "$c: đã cố định $pinned"; continue; fi
  [ -n "${ip:-}" ] || { echo "$c không chạy nên không biết IP của nó; bật cụm rồi chạy lại" >&2; exit 1; }
  if [ "$role" = loadbalancer ]; then lb+=("$c $role $ip"); else servers+=("$c $role $ip"); fi
done
# ${a[@]+…}: bash 3.2 của macOS coi mảng rỗng là biến chưa đặt khi bật set -u.
for e in ${lb[@]+"${lb[@]}"} ${servers[@]+"${servers[@]}"}; do
  # shellcheck disable=SC2086
  pin $e
done
