#!/usr/bin/env bash
# Kho sao lưu Postgres trên Google Cloud Storage + tài khoản dịch vụ mà ba nút k3s dùng để ghi vào kho.
# Không có khóa nào: barman-cloud lấy quyền từ máy ảo đang chạy. Chạy lại được.
set -euo pipefail
source "$(dirname "$0")/config.sh"
kho="gs://$BACKUP_BUCKET"
confirm "Tạo kho sao lưu $kho và tài khoản dịch vụ $NODE_SA"
run gcloud services enable iam.googleapis.com storage.googleapis.com
if exists gcloud iam service-accounts describe "$NODE_SA"; then echo "đã có $NODE_SA"
else run gcloud iam service-accounts create "${NODE_SA%%@*}" --display-name "Nút k3s cinema"; fi
if exists gcloud storage buckets describe "$kho"; then echo "đã có $kho"
else
  # Không giữ bản đã xóa: dọn cụm xong là hết tính tiền.
  run gcloud storage buckets create "$kho" --location="$REGION" \
    --uniform-bucket-level-access --public-access-prevention --soft-delete-duration=0
fi
gan() { run gcloud storage buckets add-iam-policy-binding "$kho" --member="serviceAccount:$NODE_SA" --role="$1" --format=none; }
# objectAdmin thiếu storage.buckets.get mà barman cần khi kiểm kho trước WAL đầu tiên ⇒ thêm legacyBucketReader.
for role in roles/storage.objectAdmin roles/storage.legacyBucketReader; do
  # Tài khoản vừa tạo có khi hơn một phút mới gán quyền được.
  for lan in $(seq 20); do
    if gan "$role"; then break; fi
    [ "$lan" != 20 ] || { echo "không gán được quyền $role trên $kho cho $NODE_SA" >&2; exit 1; }
    sleep 5
  done
done
echo "kho sao lưu sẵn sàng: $kho"
