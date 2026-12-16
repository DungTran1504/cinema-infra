#!/usr/bin/env bash
# tunnel.sh [start [node]|stop] — đường hầm IAP tới API k3s (mặc định node-1:6443 → localhost:16443).
# Chọn nút khác khi sắp tắt node-1 (E4) để máy quản trị vẫn gọi được API.
set -euo pipefail
source "$(dirname "$0")/config.sh"
PID_FILE="$HOME/.cinema/iap-tunnel.pid"
mkdir -p "$(dirname "$PID_FILE")"
case ${1:-start} in
  start)
    if [ -f "$PID_FILE" ] && kill -0 "$(cat "$PID_FILE")" 2>/dev/null; then echo "đường hầm đang chạy"; exit 0; fi
    node=${2:-cinema-node-1}
    zone=$(vm_field "$node" 2)
    # Nhóm tiến trình riêng (set -m): gcloud là script bọc, stop phải giết cả tiến trình con giữ cổng.
    set -m
    gcloud compute start-iap-tunnel "$node" 6443 --local-host-port=localhost:16443 \
      --zone "$zone" > "$HOME/.cinema/iap-tunnel.log" 2>&1 < /dev/null &
    echo $! > "$PID_FILE"
    set +m
    for _ in $(seq 1 20); do kubectl --context cinema-gcp get --raw /readyz >/dev/null 2>&1 && { echo "đường hầm sẵn sàng"; exit 0; }; sleep 1; done
    echo "đường hầm chưa lên, xem ~/.cinema/iap-tunnel.log"; exit 1 ;;
  stop)
    if [ -f "$PID_FILE" ]; then
      pid=$(cat "$PID_FILE")
      kill -- "-$pid" 2>/dev/null || kill "$pid" 2>/dev/null || true
    fi
    rm -f "$PID_FILE"; echo "đã tắt đường hầm" ;;
  *) echo "dùng: tunnel.sh start|stop"; exit 2 ;;
esac
