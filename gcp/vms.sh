#!/usr/bin/env bash
# Tạo 3 nút k3s (3 zone) + VM4 giám sát; bỏ qua VM đã có.
set -euo pipefail
source "$(dirname "$0")/config.sh"
confirm "Tạo ${#VMS[@]} VM ở $REGION (tính tiền theo giờ chạy)"
for v in "${VMS[@]}"; do
  IFS='|' read -r name zone ip type disk tag <<< "$v"
  exists gcloud compute instances describe "$name" --zone "$zone" && { echo "đã có $name"; continue; }
  # Nút k3s chỉ ghi được kho sao lưu (gcp/backup-bucket.sh cấp quyền). VM4 mở Grafana ra internet nên không có tài khoản nào.
  sa=(--no-service-account --no-scopes); if [ "$tag" = cinema-node ]; then sa=(--service-account "$NODE_SA" --scopes storage-rw); fi
  run gcloud compute instances create "$name" --zone "$zone" --machine-type "$type" \
    --network-interface "subnet=$SUBNET,private-network-ip=$ip" \
    --image-project "$IMAGE_PROJECT" --image-family "$IMAGE_FAMILY" \
    --boot-disk-size "${disk}GB" --boot-disk-type pd-balanced \
    --tags "$tag" --labels app=cinema --metadata enable-oslogin=TRUE "${sa[@]}"
done
echo "VM sẵn sàng"
