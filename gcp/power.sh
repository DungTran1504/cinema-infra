#!/usr/bin/env bash
# power.sh stop|start [all|nodes|ops] — tắt/bật để tiết kiệm tín dụng (đĩa vẫn tính tiền).
set -euo pipefail
source "$(dirname "$0")/config.sh"
action=${1:?stop|start}; which=${2:-all}
for v in "${VMS[@]}"; do
  IFS='|' read -r name zone _ _ _ tag <<< "$v"
  case $which in all) ;; nodes) [ "$tag" = cinema-node ] || continue ;; ops) [ "$tag" = cinema-ops ] || continue ;; *) echo "nhóm lạ: $which"; exit 2 ;; esac
  run gcloud compute instances "$action" "$name" --zone "$zone" --async
done
