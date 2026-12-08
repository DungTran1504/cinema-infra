#!/usr/bin/env bash
# VPC riêng + subnet + tường lửa: chỉ cho trong subnet, SSH và API k3s (6443) từ IAP; không mở cổng nào ra internet.
set -euo pipefail
source "$(dirname "$0")/config.sh"
confirm "Tạo mạng $NETWORK/$SUBNET ($SUBNET_RANGE) và 3 luật tường lửa trong project $PROJECT"
exists gcloud compute networks describe "$NETWORK" || \
  run gcloud compute networks create "$NETWORK" --subnet-mode=custom
exists gcloud compute networks subnets describe "$SUBNET" --region "$REGION" || \
  run gcloud compute networks subnets create "$SUBNET" --network "$NETWORK" --region "$REGION" --range "$SUBNET_RANGE"
exists gcloud compute firewall-rules describe cinema-allow-internal || \
  run gcloud compute firewall-rules create cinema-allow-internal --network "$NETWORK" \
    --direction INGRESS --action ALLOW --rules all --source-ranges "$SUBNET_RANGE"
exists gcloud compute firewall-rules describe cinema-allow-iap-ssh || \
  run gcloud compute firewall-rules create cinema-allow-iap-ssh --network "$NETWORK" \
    --direction INGRESS --action ALLOW --rules tcp:22 --source-ranges "$IAP_RANGE"
# Đường hầm IAP tới API k3s (gcp/tunnel.sh) cần luật cho đúng cổng đích; luật riêng để cụm đã dựng cũng nhận được.
exists gcloud compute firewall-rules describe cinema-allow-iap-api || \
  run gcloud compute firewall-rules create cinema-allow-iap-api --network "$NETWORK" \
    --direction INGRESS --action ALLOW --rules tcp:6443 --source-ranges "$IAP_RANGE" --target-tags cinema-node
echo "mạng sẵn sàng"
