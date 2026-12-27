# cinema-infra

Dựng cụm k3d và hạ tầng dữ liệu (CNPG + Redis Sentinel) bằng Helm; tạo Secret trong cụm.
Chart của từng ứng dụng nằm trong repo ứng dụng (`cinema-be/deploy/`, `cinema-fe/deploy/`). Thiết kế: spec §12–13.

## Yêu cầu máy

- Docker Desktop ≥ 12 GB RAM (tắt bớt container khác khi chạy k3d).
- `scripts/check-tools.sh` phải qua: docker, k3d, kubectl, helm (đúng bản ghim), k6, actionlint, jq, openssl.
- Phiên bản ghim: `VERSIONS.md` / `versions.env`.

## Dựng k3d

```bash
scripts/k3d-up.sh        # cụm cinema 3 server, Traefik ở localhost:8088, metrics-server sẵn
scripts/infra-up.sh      # operator CNPG + Secret + chart cinema-data (Postgres 3 bản, Redis Sentinel)
scripts/verify-postgres.sh
scripts/verify-redis.sh
```

Sau đó deploy 4 service từ `cinema-be`: `deploy/dev-deploy.sh` (image local) hoặc qua CI.

`k3d-up.sh` gắn IP đang có của load balancer và 3 server thành IP cố định (`scripts/k3d-pin-ips.sh`).
Nếu không gắn, mỗi lần Docker khởi động lại sẽ cấp IP theo thứ tự container lên. Load balancer có thể lấy mất IP cũ của một server, và server đó rớt khỏi etcd (log báo `not a member of the etcd cluster`, node `NotReady`).
Cụm dựng trước khi có bước này: chạy `scripts/k3d-pin-ips.sh` một lần khi cụm đang khoẻ. Script khởi động lại từng container, chạy lại nhiều lần cũng được.

Tên miền: `<slug>.cinema.localhost:8088`, `admin.cinema.localhost:8088`, `pay.cinema.localhost:8088`.

## Bí mật

- Không nằm trong git, không nằm trong GitHub. Giá trị gốc ở `secrets/k3d.env` (chép từ `secrets/k3d.env.example`, quyền 600).
- `scripts/apply-secrets.sh secrets/k3d.env` tạo/cập nhật Secret trong namespace `cinema` (chạy lại bao nhiêu lần cũng được).
- Sinh lại mật khẩu trong file env mà không in ra: `scripts/rotate-secrets.sh <file> <SECRET.KEY>…` (chỉ mật khẩu và token tự đặt). Cụm đang chạy thì còn phải đẩy Secret vào đúng cụm rồi khởi động lại dịch vụ dùng khóa đó, vì pod chỉ đọc Secret lúc khởi động:

  ```bash
  KUBE_CONTEXT=cinema-gcp scripts/apply-secrets.sh secrets/gcp.env      # k3d: KUBE_CONTEXT=k3d-cinema … secrets/k3d.env
  kubectl --context cinema-gcp -n cinema rollout restart deploy/payment-mock   # paymock-admin; booking-qr → booking-service; cinema-internal → cả bốn
  ```

  Khóa `pg-*` và `_grafana.ADMIN_PASSWORD` còn được lưu trong Postgres, Grafana; `_k3s.K3S_TOKEN` nằm trong cụm: các lệnh trên không đổi được chúng, chỉ sinh lại trước khi dựng cụm.
- Token đọc GHCR: `GHCR_USER=… GHCR_TOKEN=… scripts/ghcr-secret.sh` (token classic, chỉ `read:packages`).

## Runner tự host

Job `deploy` của CI chạy trên runner tự host có nhãn `cinema-k3d`, đặt trên máy chạy k3d.
Runner tự kết nối ra GitHub để nhận việc, không cần mở cổng vào máy/cụm.

1. GitHub → repo `cinema-be` → Settings → Actions → Runners → New self-hosted runner → macOS ARM64, làm theo lệnh hướng dẫn.
2. Khi `config.sh` hỏi nhãn, thêm `cinema-k3d`.
3. Chạy dạng service: `./svc.sh install && ./svc.sh start`.
4. Máy này cần `kubectl` (context `k3d-cinema`) và `helm` đúng bản ghim.

`cinema-fe` cần runner riêng (tài khoản cá nhân không dùng chung runner giữa các repo): làm lại các bước trên ở repo đó, trong một thư mục khác. Runner trên cụm GCP (nhãn `cinema-gcp`): `gcp/runner-install.sh <owner>/<repo>`, xem `gcp/RUNBOOK.md` mục 1.

## Dọn dẹp

```bash
scripts/k3d-down.sh
```
