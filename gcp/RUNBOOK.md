# Sổ tay vận hành cụm GCP

Spec §12, §17. Mọi lệnh chạy từ thư mục `cinema-infra/` trên máy quản trị. Chi phí ước (Singapore, 24/7): 3 nút + VM4 + đĩa + IP ≈ 55–60 USD/tuần.

## 0. Trước khi dựng (một lần)

1. Cài `gcloud`, `gcloud auth login`, `gcloud config set project <id>`; xem hạn mức vCPU vùng `asia-southeast1` (cần 8 vCPU: 3×2 + 2) — spec §19.
2. Tên miền + Cloudflare + R2: làm theo `gcp/CLOUDFLARE.md`; điền `secrets/gcp.env` (chép từ `secrets/gcp.env.example`, ô `<rand>` = `openssl rand -hex 24`), `charts/cinema-data/values-gcp.yaml` (`ACCOUNT_ID`).
3. `scripts/gen-jwt.sh` (khóa JWT riêng cho GCP), `scripts/set-domain.sh <domain>`.

## 1. Dựng

```bash
gcp/up.sh                 # hỏi trước mỗi bước tạo tài nguyên; YES=1 để bỏ hỏi; DRY_RUN=1 để chỉ in lệnh
```

Thứ tự bên trong: mạng → 4 VM → k3s HA → kubeconfig + đường hầm IAP → Traefik/CoreDNS 3 bản → CNPG → Secret → Postgres + Redis → cloudflared → Alloy/kube-state-metrics → VM4 (Prometheus/Loki/Grafana) → kiểm. Deploy 4 service: cài runner (`gcp/runner-install.sh <owner>/cinema-be`) rồi vào GitHub → Actions → **deploy** → Run workflow (env `gcp`, tick service, để trống tag = bản mới nhất); hoặc `IMAGE_REGISTRY=ghcr.io/<owner> TAG=<sha12> gcp/up.sh`.

Kiểm: `scripts/verify-gcp-cluster.sh`, `KUBE_CONTEXT=cinema-gcp scripts/verify-postgres.sh`, `… verify-redis.sh quick`, smoke qua tên miền thật:

```bash
CORE=https://admin.<domain> BOOK=https://admin.<domain> PAY=https://pay.<domain> METRICS=… ../cinema-be/scripts/smoke.sh
```

Sao lưu đầu tiên: ScheduledBackup có `immediate: true` nên CNPG chụp base backup ngay khi dựng. Khoảng 10 phút sau `up.sh` chạy `scripts/verify-backup.sh`; FAIL vì chưa có bản nào thì xem `kubectl --context cinema-gcp -n cinema get backups.postgresql.cnpg.io` và tạo tay một bản (mục 3).

## 2. Hằng ngày

- Mở đường hầm API: `gcp/tunnel.sh start` (context `cinema-gcp`); tắt: `gcp/tunnel.sh stop`.
- Tiết kiệm: `gcp/power.sh stop ops` khi không thí nghiệm; `gcp/power.sh stop all` ban đêm; bật lại `gcp/power.sh start all` (k3s tự lên, chờ ~2 phút; mở lại đường hầm).
- Grafana: `https://grafana.<domain>` (qua Cloudflare Access).
- Nút vặn sự cố: `https://pay.<domain>/admin/chaos` (qua Cloudflare Access, rồi mật khẩu `paymock-admin`).
- SSH: `gcp/ssh.sh cinema-node-1`.
- Chạy E7: k6 đi đường nội bộ nên không vướng Access, nhưng `chaos.sh` thì vướng: Access trả 302 nên lệnh báo lỗi và E7 dừng. Mở đường riêng tới cổng rồi chạy từ `cinema-be/`:

```bash
kubectl --context cinema-gcp -n cinema port-forward svc/payment-mock 18184:8080   # để chạy ở cửa sổ khác
TARGET=gcp PAY=http://localhost:18184 experiments/run-e7.sh                       # dòng "== pha …" phải in ra cấu hình
```

## 3. Sao lưu và khôi phục Postgres

- WAL đẩy liên tục + base backup hằng ngày 02:00 giờ VN lên R2, giữ 7 ngày. Kiểm: `scripts/verify-backup.sh`.
- Sao lưu tay (bản `immediate` lúc dựng lỗi, hoặc trước thí nghiệm phá dữ liệu), rồi chờ `completed` bằng `… get backups.postgresql.cnpg.io -w`:

```bash
kubectl --context cinema-gcp -n cinema create -f - <<'EOF'
apiVersion: postgresql.cnpg.io/v1
kind: Backup
metadata:
  generateName: cinema-pg-tay-
spec:
  method: barmanObjectStore
  cluster:
    name: cinema-pg
EOF
```

- Khôi phục thử (nên làm một lần trước khi thí nghiệm E4): tạo Cluster mới `cinema-pg-restore` với `bootstrap.recovery.source` trỏ `externalClusters` dùng cùng `barmanObjectStore` (CNPG docs "Recovery from an object store"), so số đơn PAID với cụm đang chạy, rồi xóa Cluster thử.
- Khi nâng CNPG ≥ 1.32: chuyển `barmanObjectStore` sang plugin Barman Cloud (cần cert-manager).

## 4. Sự cố thường gặp

| Triệu chứng | Xử lý |
|---|---|
| `kubectl --context cinema-gcp` treo | đường hầm IAP rớt: `gcp/tunnel.sh stop && gcp/tunnel.sh start` (nút chết thì `start cinema-node-2`) |
| Job deploy CI chờ mãi | runner offline: `gcp/ssh.sh cinema-node-1 'sudo ~/actions-runner/svc.sh status'`; node-1 chết thì tạm không deploy được, ứng dụng vẫn chạy |
| Pod `ImagePullBackOff` | secret `ghcr-pull` thiếu/hết hạn: `KUBE_CONTEXT=cinema-gcp GHCR_USER=… GHCR_TOKEN=… scripts/ghcr-secret.sh` |
| Grafana không có số liệu | VM4 tắt hoặc Alloy không tới `10.10.0.20`: `gcp/power.sh start ops`, `kubectl -n monitoring logs ds/alloy` |
| Sau khi k3s khởi động lại CoreDNS về 1 bản | chạy lại `gcp/harden-system.sh` (nếu lặp lại: chuyển sang `--disable coredns` + tự cài) |

## 5. Trước khi bán

Tắt các chế độ thí nghiệm trong `cinema-be/deploy/values/gcp/` (qua PR), rồi deploy lại `payment-mock` và `booking-service`:

| File | Khóa | Đổi thành | Để lại thì |
|---|---|---|---|
| `payment-mock.yaml` | `chaos-enabled` | `false` | người vào được `/admin` làm hỏng thanh toán của mọi rạp |
| `payment-mock.yaml` | `simulate-enabled` | `false` | một lời gọi API là đơn thành đã trả tiền, không cần mở trang cổng |
| `booking-service.yaml` | `exempt-cidrs` | xóa cả khóa | VM4 gọi không bị giới hạn |

Kiểm: `https://pay.<domain>/admin/chaos` trả 404 (sau khi qua Access); `curl -X POST "https://pay.<domain>/api/payments/x/simulate?result=success"` trả 404 với câu "Không bật chế độ giả lập". Giữ nguyên ứng dụng Access.

`payment-mock` là cổng giả: khách bấm "Thanh toán thành công" là có vé. Bán thật thì phải nối cổng thanh toán thật trước.

## 6. Dọn dẹp — trước 12/02/2027 (tín dụng hết ~14/02)

1. Xuất ảnh/dashboard Grafana cần giữ; chép `cinema-be/docs/experiments/` đã đủ.
2. `gcp/destroy.sh` (gõ `cinema` để xác nhận) — xóa 4 VM, tường lửa, mạng.
3. Cloudflare: xóa 2 tunnel; R2: xóa bucket `cinema-pg-backup` nếu không giữ (gói miễn phí 10 GB).
4. GitHub: gỡ runner `cinema-node-1` khỏi repo.
