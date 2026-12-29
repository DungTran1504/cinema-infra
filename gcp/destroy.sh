#!/usr/bin/env bash
# Xóa toàn bộ tài nguyên GCP của dự án (VM, tường lửa, mạng, tài khoản dịch vụ); kho sao lưu hỏi riêng. Không hoàn tác được.
set -euo pipefail
source "$(dirname "$0")/config.sh"
if [ "${DRY_RUN:-}" != 1 ]; then
  read -r -p "XÓA VĨNH VIỄN 4 VM + mạng $NETWORK trong project $PROJECT. Gõ 'cinema' để xác nhận: " a
  [ "$a" = cinema ] || { echo "dừng"; exit 1; }
fi
loi=0; xoa() { run "$@" || loi=$((loi + 1)); }
for v in "${VMS[@]}"; do
  IFS='|' read -r name zone _ <<< "$v"
  xoa gcloud compute instances delete "$name" --zone "$zone" --quiet
done
for r in cinema-allow-internal cinema-allow-iap-ssh cinema-allow-iap-api; do
  xoa gcloud compute firewall-rules delete "$r" --quiet
done
xoa gcloud compute networks subnets delete "$SUBNET" --region "$REGION" --quiet
xoa gcloud compute networks delete "$NETWORK" --quiet
xoa gcloud iam service-accounts delete "$NODE_SA" --quiet
kho="gs://$BACKUP_BUCKET"; b=
if [ "${DRY_RUN:-}" != 1 ]; then
  read -r -p "Xóa luôn kho sao lưu $kho (không lấy lại được)? Gõ 'xoa' để xóa, Enter để giữ: " b || true
fi
if [ "$b" = xoa ] || [ "${DRY_RUN:-}" = 1 ]; then xoa gcloud storage rm --recursive "$kho"
else echo "giữ kho sao lưu $kho (vẫn tính tiền theo dung lượng)"; fi
[ "$loi" = 0 ] || { echo "$loi lệnh xóa lỗi (xem ở trên; thứ đã xóa từ trước cũng báo lỗi). Máy còn sót vẫn tính tiền, kiểm: gcloud compute instances list"; exit 1; }
echo "đã xóa"
