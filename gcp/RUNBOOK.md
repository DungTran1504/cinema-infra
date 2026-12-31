# Sổ tay vận hành cụm GCP

Spec §12, §17. Mọi lệnh chạy từ thư mục `cinema-infra/` trên máy quản trị. Chi phí ước (Singapore, 24/7): 3 nút + VM4 + đĩa + IP ≈ 55–60 USD/tuần.

## 0. Trước khi dựng (một lần)

1. Cài `gcloud` (`brew install --cask gcloud-cli`), `gcloud auth login`, `gcloud config set project <id>`; bật Compute Engine API và IAP API. Xem số dư, ngày hết tín dụng và hạn mức vùng `asia-southeast1`: 8 vCPU (3×2 + 2; gói dùng thử thường chặn đúng ở 8), 4 IP ngoài, 180 GB đĩa — spec §19.
2. Trước hết chép `secrets/gcp.env.example` thành `secrets/gcp.env` (đã có `gcp.env` thì không chép: đè là mất token), ô `<rand>` = `openssl rand -hex 24`. Rồi tên miền (tắt tự gia hạn) + Cloudflare: làm theo `gcp/CLOUDFLARE.md`, gồm mục 6 `Cài đặt trang`, dán hai token vào `gcp.env`. File `gcp.env` cũ còn hai dòng `r2-backup.*` thì xóa: `sed -i '' '/^r2-backup\./d' secrets/gcp.env`.
3. `scripts/gen-jwt.sh` (khóa JWT riêng cho GCP), `scripts/set-domain.sh <domain>` (sửa `cinema-be` và `cinema-fe`; mở PR và merge trước khi deploy, workflow đọc values từ repo).
4. Sinh lại hai mật khẩu đã lộ (script không in giá trị nào):

   ```bash
   scripts/rotate-secrets.sh secrets/gcp.env paymock-admin.PAYMOCK_ADMIN_PASSWORD core-bootstrap.CINEMA_BOOTSTRAP_PLATFORM_ADMIN_PASSWORD
   ```

   Phải xong **trước lần khởi động đầu tiên** của `core-api`: tài khoản chủ nền tảng chỉ tạo một lần, đổi Secret sau đó không đổi được mật khẩu.
5. GitHub → `cinema-fe` → Settings → Actions → General → `Require approval for all external contributors`.

## 1. Dựng

```bash
gcp/up.sh                 # hỏi trước mỗi bước tạo tài nguyên; YES=1 để bỏ hỏi; DRY_RUN=1 để chỉ in lệnh
```

Thứ tự bên trong: kho sao lưu → mạng → 4 VM → k3s HA → kubeconfig + đường hầm IAP → Traefik/CoreDNS 3 bản → CNPG → Secret → Postgres + Redis → cloudflared → Alloy/kube-state-metrics → VM4 (Prometheus/Loki/Grafana) → kiểm.

Deploy lần đầu, backend trước rồi giao diện:

1. Cài hai runner (mỗi repo một cái, cùng nằm trên node-1): `gcp/runner-install.sh <owner>/cinema-be`, rồi `gcp/runner-install.sh <owner>/cinema-fe`. Token lấy ở repo → Settings → Actions → Runners → New self-hosted runner, dán khi script hỏi.
2. `cinema-be` → Actions → **deploy** → Run workflow (env `gcp`, tick 4 service, để trống tag = bản mới nhất). Workflow tìm tag riêng cho từng dịch vụ.
3. `cinema-fe` → Actions → **deploy** → `booking-web`, rồi `cinema-admin`, rồi `platform-admin`, mỗi app một lần chạy. Image không kéo được thì đặt ba gói `cinema-fe-*` thành public.

Kiểm: `scripts/verify-gcp-cluster.sh`, `scripts/verify-backup.sh` (bản sao lưu đầu tiên cần vài phút), `KUBE_CONTEXT=cinema-gcp scripts/verify-postgres.sh`, `… verify-redis.sh quick`, smoke qua tên miền thật (tạo một rạp thử rồi khóa lại):

```bash
../cinema-be/deploy/smoke-cluster.sh gcp
```

Sau khi deploy giao diện: nạp hai rạp mẫu (chạy lại được), rồi kiểm đường vào của ba app:

```bash
../cinema-fe/deploy/seed-cluster.sh gcp
ACCESS=0 ../cinema-fe/deploy/smoke-web.sh https <domain> may-xanh
```

`ACCESS=0` vì tạm không dùng Cloudflare Access (`CLOUDFLARE.md` mục 4): trang nền tảng và nút vặn sự cố mở ra internet, chỉ có mật khẩu bảo vệ. Quên `ACCESS=0` thì script báo `DỪNG LẠI`.

Sao lưu đầu tiên: ScheduledBackup có `immediate: true` nên CNPG chụp base backup ngay khi dựng. Khoảng 10 phút sau `up.sh` chạy `scripts/verify-backup.sh`; FAIL vì chưa có bản nào thì xem `kubectl --context cinema-gcp -n cinema get backups.postgresql.cnpg.io` và tạo tay một bản (mục 3).

## 2. Hằng ngày

- Mở đường hầm API: `gcp/tunnel.sh start` (context `cinema-gcp`); tắt: `gcp/tunnel.sh stop`.
- Tiết kiệm: `gcp/power.sh stop ops` khi không thí nghiệm; `gcp/power.sh stop all` ban đêm; bật lại `gcp/power.sh start all` (k3s tự lên, chờ ~2 phút; mở lại đường hầm rồi chạy `scripts/verify-gcp-cluster.sh`).
- Grafana: `https://grafana.<domain>` (mật khẩu `_grafana.ADMIN_PASSWORD`).
- Nút vặn sự cố: `https://pay.<domain>/admin/chaos` (mật khẩu `paymock-admin`).
- Trang quản trị nền tảng: `https://platform.<domain>`.
- SSH: `gcp/ssh.sh cinema-node-1`.
- Chạy E7: k6 đi đường nội bộ; `chaos.sh` với `TARGET=gcp` tự mở `kubectl port-forward` tới `payment-mock`. Chạy từ `cinema-be/` (cần đường hầm API đang mở):

```bash
TARGET=gcp experiments/run-e7.sh    # dòng "== pha …" phải in ra cấu hình
```

## 3. Sao lưu và khôi phục Postgres

- WAL đẩy liên tục + base backup hằng ngày 02:00 giờ VN lên Google Cloud Storage (`gs://<mã project>-cinema-pg-backup`, Singapore, trừ vào tín dụng), giữ 7 ngày. Kiểm: `scripts/verify-backup.sh`.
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
- Không có khóa nào phải giữ: ba nút k3s chạy bằng tài khoản dịch vụ `cinema-node`, chỉ có quyền trên kho này (`gcp/backup-bucket.sh`). Đổi lại, pod nào trong cụm cũng mượn được quyền đó, gồm đọc và xóa bản sao lưu.
- Log có `Expected empty archive`: thư mục `cinema-pg` trong kho còn WAL của cụm cũ nên cụm mới không đẩy được, ổ 10 GB sẽ đầy dần. `up.sh` đã chặn từ đầu; vẫn gặp thì dời thư mục cũ (`gcloud storage mv gs://<kho>/cinema-pg gs://<kho>/cinema-pg-cu`), Postgres tự đẩy lại WAL; rồi sao lưu tay một bản (lệnh trên), vì bản `immediate` có thể đã lỗi.
- `ContinuousArchiving` ≠ True: xem log `barman-cloud` trong pod `cinema-pg-*`. Lỗi 403 thì chạy lại `gcp/backup-bucket.sh`; không lấy được quyền thì kiểm VM có đúng tài khoản dịch vụ: `gcloud compute instances describe cinema-node-1 --zone asia-southeast1-b --format='value(serviceAccounts)'`.
- Khi nâng CNPG ≥ 1.32: chuyển `barmanObjectStore` sang plugin Barman Cloud (cần cert-manager).

## 4. Sự cố thường gặp

| Triệu chứng | Xử lý |
|---|---|
| `kubectl --context cinema-gcp` treo | đường hầm IAP rớt: `gcp/tunnel.sh stop && gcp/tunnel.sh start` (nút chết thì `start cinema-node-2`) |
| Job deploy CI chờ mãi | runner offline: `gcp/ssh.sh cinema-node-1 'cd ~/actions-runner && sudo ./svc.sh status'` (repo `cinema-fe`: `~/actions-runner-cinema-fe`); node-1 chết thì tạm không deploy được, ứng dụng vẫn chạy |
| Pod `ImagePullBackOff` | secret `ghcr-pull` thiếu/hết hạn: `KUBE_CONTEXT=cinema-gcp GHCR_USER=… GHCR_TOKEN=… scripts/ghcr-secret.sh` |
| Grafana không có số liệu | VM4 tắt hoặc Alloy không tới `10.10.0.20`: `gcp/power.sh start ops`, `kubectl -n monitoring logs ds/alloy` |
| `verify-gcp-cluster.sh` báo CoreDNS không trải đủ 3 nút | chạy lại `gcp/harden-system.sh`: script xóa bản thừa để bản thay thế sang nút trống |
| Tạo hoặc khóa rạp báo lỗi, log có `Bỏ lời gọi nội bộ gửi từ` | đồng hồ các nút lệch (lời gọi nội bộ cũ hơn 4 giây bị từ chối): `scripts/verify-gcp-cluster.sh` báo nút nào; chữa: `gcp/ssh.sh <nút> 'sudo systemctl restart chrony'`, chờ một phút rồi chạy lại script. Không có dịch vụ tên `chrony` thì tìm tên: `gcp/ssh.sh <nút> 'systemctl list-units --type=service' \| grep -Ei 'chrony\|timesync\|ntp'` |
| Rạp mới tạo không mở được, các tên khác vẫn chạy | tunnel không nhận `*` (`CLOUDFLARE.md` mục 2): mỗi rạp mới thêm tay một Published application `<rạp>` |

## 5. Triển khai và quay lui

Actions → **deploy** ở repo tương ứng. **Nâng cấp cụm đang có dữ liệu:** mỗi dòng một lần chạy riêng, xong hẳn mới sang dòng sau.

| # | Triển khai | Vì sao đứng đây | Migration và khóa bảng (đợt 12/2026) |
|---|---|---|---|
| 1 | `booking-service` | `core-api` mới gọi API mới của nó; lên ngược thì mở bán và đổi trạng thái phim trả 502 (#31) | V3, V4, V6 thêm cột, khóa chớp mắt. V5, V7, V8, V9 tạo index: chặn ghi `orders`, riêng V7 đo được 132 ms với 100.000 đơn |
| 2 | `payment-mock` | `core-api` mới hỏi số liệu của nó. Bản cũ hơn cinema-be#24 chưa có API hủy giao dịch: giữa dòng 1 và 2 khách chưa tự hủy đơn được | V2 thêm cột; V3 thêm cột và ba index, có thể khóa chéo với khách đang trả tiền (bấm lại được) |
| 3 | `core-api` | Sau hai dịch vụ kia (#31, #33, #36) | V7 ghi lại cả bảng `refresh_token`; V6, V8, V9, V10 thêm cột |
| 4 | `realtime-gateway` | Không phụ thuộc ai; thay bản thì trình duyệt tự nối lại | không |
| 5 | `booking-web` → `cinema-admin` → `platform-admin` | Giao diện mới cần API mới. Trang khách trước, vì bản cũ không hiểu đơn đang hoàn tiền (#33) | không |

- Lúc thay bản 1 và 3, vài lượt có thể lỗi 500 rồi tự hết: pod cũ còn `select *` khi bảng thêm cột. Chọn lúc vắng.
- Chưa tạo nhân viên mới cho tới khi `core-api` thay hết pod cũ (#33).
- **Bấm tay sau bước 3:** phim đã ngừng chiếu từ trước mà còn suất mở bán thì mở trang Phim, lưu lại từng phim một lần (#31). Chỉ cần ở cụm có dữ liệu cũ.

**Cụm mới:** bốn dịch vụ backend chạy một lần, rồi ba app theo thứ tự dòng 5.

**Quay lui:** Actions → **deploy** → chọn đúng một phần, điền tag cũ. Deploy hỏng thì Helm tự quay về.

- Giao diện: quay về lúc nào cũng được, khoảng 10 giây.
- Backend: quay giao diện về trước, rồi `core-api`, rồi `booking-service`. Migration chỉ thêm nên bản cũ vẫn khởi động được trên DB mới.
- Trước khi lùi `booking-service` hoặc `core-api` qua #33: chờ hết đơn đang hoàn tiền (`booking_stuck_refunds` và số ở menu Đơn hàng về 0). Trước khi lùi qua #31: chuyển trạng thái phim cần chiếu lại trước.

## 6. Trước khi bán

Tắt các chế độ thí nghiệm trong `cinema-be/deploy/values/gcp/` (qua PR), rồi deploy lại `payment-mock` và `booking-service`:

| File | Khóa | Đổi thành | Để lại thì |
|---|---|---|---|
| `payment-mock.yaml` | `chaos-enabled` | `false` | người vào được `/admin` làm hỏng thanh toán của mọi rạp |
| `payment-mock.yaml` | `simulate-enabled` | `false` | một lời gọi API là đơn thành đã trả tiền, không cần mở trang cổng |
| `booking-service.yaml` | `exempt-cidrs` | xóa cả khóa | VM4 gọi không bị giới hạn |

Kiểm: `https://pay.<domain>/admin/chaos` trả 404; `curl -X POST "https://pay.<domain>/api/payments/x/simulate?result=success"` trả 404 với câu "Không bật chế độ giả lập".

Gỡ luôn `X-Robots-Tag` để máy tìm kiếm thấy trang: xóa dòng đó ở `cinema-fe/deploy/nginx/security-headers.conf` cùng dòng kiểm `X-Robots-Tag` ở `cinema-fe/deploy/test-image.sh` (cùng một PR, thiếu thì CI đỏ, không có image), đợi CI build image, rồi deploy lại ba app. `curl -sI https://<domain>/` không còn header này.

`payment-mock` là cổng giả: khách bấm "Thanh toán thành công" là có vé. Bán thật thì phải nối cổng thanh toán thật trước.

## 7. Dọn dẹp — trước 08/02/2027 (tín dụng hết 10/02)

1. Xuất ảnh/dashboard Grafana cần giữ; chép `cinema-be/docs/experiments/` đã đủ.
2. `gcp/destroy.sh` (gõ `cinema` để xác nhận) — xóa 4 VM, tường lửa, mạng, tài khoản dịch vụ. Script hỏi riêng kho sao lưu: gõ `xoa` để xóa, Enter để giữ (giữ thì vẫn tính tiền; muốn giữ lâu dài thì tải về máy trước khi hết tín dụng: `gcloud storage cp -r gs://<kho> .`). Script thoát lỗi thì chạy lại tới khi `gcloud compute instances list` trống (thứ đã xóa rồi cũng báo lỗi).
3. Cloudflare: xóa 2 tunnel `cinema-*` và ba bản ghi DNS của chúng (giữ `app`, `cdp`, `tracking`).
4. GitHub: gỡ runner `cinema-node-1` khỏi **cả hai** repo `cinema-be` và `cinema-fe`.
5. Google Cloud → Billing: kiểm đã hết phát sinh phí.
