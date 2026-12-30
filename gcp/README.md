# gcp/ — dựng cụm trên Google Cloud

Script `gcloud` thuần bash. Mọi script tạo tài nguyên hỏi `[y/N]` (bỏ qua bằng `YES=1`); `DRY_RUN=1` chỉ in lệnh.
Hướng dẫn đầy đủ (dựng, bật/tắt, sao lưu, dọn trước 08/02/2027): `RUNBOOK.md`. Tên miền + Cloudflare: `CLOUDFLARE.md`.

Kiểm cụm sau khi dựng (gồm đồng hồ ba nút): `../scripts/verify-gcp-cluster.sh`.

| Script | Việc |
|---|---|
| `network.sh` | VPC `cinema-vpc`, subnet `10.10.0.0/24`, tường lửa (trong subnet + SSH từ IAP) |
| `backup-bucket.sh` | kho sao lưu Postgres trên Google Cloud Storage + tài khoản dịch vụ của ba nút |
| `vms.sh` | 3 nút e2-standard-2 (khu b, b, c) + `cinema-ops` e2-medium |
| `k3s-install.sh` | k3s HA 3 server (etcd nhúng) |
| `kubeconfig.sh`, `tunnel.sh` | context `cinema-gcp` qua đường hầm IAP `localhost:16443` |
| `harden-system.sh` | Traefik 3 bản NodePort 30080, CoreDNS 3 bản |
| `power.sh stop/start` | tắt/bật VM |
| `ssh.sh <vm>` | SSH qua IAP |
| `runner-install.sh <owner>/<repo>` | runner GitHub Actions trên node-1, mỗi repo một runner |
| `destroy.sh` | xóa toàn bộ (kho sao lưu hỏi riêng) |
