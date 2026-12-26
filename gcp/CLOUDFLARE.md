# Tên miền và Cloudflare Tunnel (người dùng làm)

Cổng vào duy nhất từ internet là Cloudflare Tunnel: cloudflared trong cụm **kết nối ra** Cloudflare, VM không mở cổng web nào (spec §5, §12).

## 1. Tên miền

1. Mua tên miền (~1–2 USD năm đầu). Ký hiệu bên dưới: `<domain>`.
2. Cloudflare → Add a site → gói Free → đổi nameserver ở nơi mua tên miền về Cloudflare; chờ trạng thái **Active**.
3. `cinema-infra/scripts/set-domain.sh <domain>` — thay `DOMAIN` trong values GCP của `cinema-be`.

## 2. Tunnel cho cụm

1. Zero Trust → Networks → Tunnels → **Create a tunnel** → Cloudflared → tên `cinema-cluster`.
2. Chép **token** (chuỗi dài sau `--token`) vào `cinema-infra/secrets/gcp.env`, dòng `cloudflared-token.TUNNEL_TOKEN=`.
3. Public Hostnames — thêm 2 dòng, cả hai trỏ `HTTP` → `traefik.kube-system.svc.cluster.local:80`:
   - Subdomain `*` , Domain `<domain>`
   - Subdomain trống, Domain `<domain>`
   Cloudflare tự tạo bản ghi DNS CNAME; với `*` nếu không tự tạo thì thêm tay CNAME `*` → `<tunnel-id>.cfargotunnel.com` (proxied).
4. WebSocket bật mặc định. Kiểm ngay ngày đầu (spec §19): `wss://<slug>.<domain>/ws` nhận `snapshot`. Wildcard không chạy thì khai từng tên miền con cho rạp.

## 3. Tunnel cho Grafana (VM4)

1. Tạo tunnel thứ hai `cinema-grafana`; token chép vào `cinema-infra/secrets/gcp.env`, dòng `_grafana.TUNNEL_TOKEN=` (chỉ dùng trên máy quản trị: `ops/install.sh` tự sinh `.env` cho VM4, không đẩy vào cụm).
2. Public Hostname: `grafana.<domain>` → `HTTP` → `grafana:3000`.
3. Zero Trust → Access → Applications → Self-hosted `grafana.<domain>`, policy Allow theo email của bạn (miễn phí ≤ 50 người dùng).

## 4. Access cho trang nút vặn sự cố

`pay.<domain>` mở cho khách trả tiền, nhưng `pay.<domain>/admin` là trang bật sự cố của cổng thanh toán, ảnh hưởng mọi rạp. Trang này đã có mật khẩu riêng; Access là lớp thứ hai.

1. Zero Trust → Access → Applications → Add an application → **Self-hosted**, tên `cinema-chaos`.
2. Application domain: Subdomain `pay`, Domain `<domain>`, **Path `admin`** (gồm mọi đường dẫn bên dưới). Bỏ trống Path thì khách không trả tiền được.
3. Policy Allow theo email của bạn, như Grafana.
4. Kiểm ở cửa sổ ẩn danh:
   - `https://pay.<domain>/admin/chaos` và `https://pay.<domain>/admin/api/chaos` phải gặp trang đăng nhập Access.
   - `https://pay.<domain>/pay/x` thì không: cổng trả lời "Không tìm thấy giao dịch".

## 5. R2 cho sao lưu Postgres

1. R2 → Create bucket `cinema-pg-backup` (vùng tự động).
2. R2 → Manage API tokens → quyền **Object Read & Write** chỉ bucket này → chép Access Key ID / Secret vào `gcp.env` (`r2-backup.ACCESS_KEY_ID`, `r2-backup.ACCESS_SECRET_KEY`).
3. Ghi `<account-id>` (trên trang R2) vào `charts/cinema-data/values-gcp.yaml` (`postgres.backup.endpointURL`).
