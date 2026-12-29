#!/usr/bin/env bash
# Xóa toàn bộ tài nguyên GCP của dự án (VM, tường lửa, mạng, tài khoản dịch vụ); kho sao lưu hỏi riêng. Không hoàn tác được.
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
run gcloud iam service-accounts delete "$NODE_SA" --quiet || true
kho="gs://$BACKUP_BUCKET"; b=
if [ "${DRY_RUN:-}" != 1 ]; then
  read -r -p "Xóa luôn kho sao lưu $kho (không lấy lại được)? Gõ 'xoa' để xóa, Enter để giữ: " b || true
fi
if [ "$b" = xoa ] || [ "${DRY_RUN:-}" = 1 ]; then run gcloud storage rm --recursive "$kho"
else echo "giữ kho sao lưu $kho (vẫn tính tiền theo dung lượng)"; fi
echo "đã xóa"
