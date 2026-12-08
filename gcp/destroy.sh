#!/usr/bin/env bash
# Xóa toàn bộ tài nguyên GCP của dự án (VM, tường lửa, mạng). Không hoàn tác được.
set -euo pipefail
source "$(dirname "$0")/config.sh"
if [ "${DRY_RUN:-}" != 1 ]; then
  read -r -p "XÓA VĨNH VIỄN 4 VM + mạng $NETWORK trong project $PROJECT. Gõ 'cinema' để xác nhận: " a
  [ "$a" = cinema ] || { echo "dừng"; exit 1; }
fi
for v in "${VMS[@]}"; do
  IFS='|' read -r name zone _ <<< "$v"
  run gcloud compute instances delete "$name" --zone "$zone" --quiet || true
done
for r in cinema-allow-internal cinema-allow-iap-ssh cinema-allow-iap-api; do
  run gcloud compute firewall-rules delete "$r" --quiet || true
done
run gcloud compute networks subnets delete "$SUBNET" --region "$REGION" --quiet || true
run gcloud compute networks delete "$NETWORK" --quiet || true
echo "đã xóa"
