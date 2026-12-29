# Tên miền và Cloudflare Tunnel (người dùng làm)

Cổng vào duy nhất từ internet là Cloudflare Tunnel: cloudflared trong cụm **kết nối ra** Cloudflare, VM không mở cổng web nào (spec §5, §12).

Tên menu của Cloudflare hay đổi: không thấy đúng đường dẫn ghi dưới đây thì gõ tên cài đặt vào ô tìm kiếm của bảng điều khiển.

## 1. Tên miền

1. Mua tên miền (~1–2 USD năm đầu). Ký hiệu bên dưới: `<domain>`.
2. Cloudflare → Add a site → gói Free → đổi nameserver ở nơi mua tên miền về Cloudflare; chờ trạng thái **Active**.
3. `cinema-infra/scripts/set-domain.sh <domain>` — thay `DOMAIN` trong values GCP của `cinema-be` và `cinema-fe` (cần cả hai repo nằm cạnh `cinema-infra`).

## 2. Tunnel cho cụm

Đã làm ngày 29/12/2026 (cả hai tunnel ở mục 2 và 3), còn chép token.

1. Networking → Tunnels → **Create Tunnel** → tên `cinema-cluster`. Không chạy lệnh cài đặt trang đó hiện ra.
2. Tunnel → tab Overview → chép lệnh cài đặt, chỉ lấy **token** (chuỗi dài bắt đầu bằng `eyJ`) dán vào `cinema-infra/secrets/gcp.env`, dòng `cloudflared-token.TUNNEL_TOKEN=`.
3. Tab Routes → **Add route** → **Published application**: 2 dòng, cả hai có Service URL `http://traefik.kube-system.svc.cluster.local:80`:
   - Subdomain `*` , Domain `<domain>`
   - Subdomain trống, Domain `<domain>`
   Cloudflare tự tạo bản ghi DNS CNAME; với `*` nếu không tự tạo thì thêm tay CNAME `*` → `<tunnel-id>.cfargotunnel.com` (proxied).
4. WebSocket bật mặc định. Kiểm ngay ngày đầu (spec §19): `wss://<slug>.<domain>/ws` nhận `snapshot`. Wildcard không chạy thì khai từng tên miền con cho rạp.
5. **Dự phòng khi tunnel không nhận `*`:** ở tab Routes, thay dòng `*` bằng từng Subdomain `admin`, `platform`, `pay` và một dòng cho mỗi `<rạp>`, cùng Service như trên. Khi đó tạo rạp mới phải thêm tay một dòng (`RUNBOOK.md` mục 4).

## 3. Tunnel cho Grafana (VM4)

1. Tạo tunnel thứ hai `cinema-grafana`; token chép vào `cinema-infra/secrets/gcp.env`, dòng `_grafana.TUNNEL_TOKEN=` (chỉ dùng trên máy quản trị: `ops/install.sh` tự sinh `.env` cho VM4, không đẩy vào cụm).
2. Tab Routes → Published application: Subdomain `grafana`, Service URL `http://grafana:3000`.

## 4. Access cho ba trang riêng (tùy chọn, hiện KHÔNG dùng)

**Quyết định 29/12/2026: tạm không bật.** Gói Zero Trust 0 đồng vẫn bắt khai thẻ hoặc PayPal. `grafana`, `platform` và `pay/admin` mở ra internet, chỉ có mật khẩu bảo vệ, nên:

- Mật khẩu của cả ba phải là chuỗi ngẫu nhiên (`openssl rand -hex 24`), không tự đặt. Riêng `pay/admin` không giới hạn số lần thử mật khẩu (`core-api` và Grafana có chặn thử liên tiếp).
- Hai mật khẩu đã lộ phải sinh lại trước khi dựng (`RUNBOOK.md` mục 0 bước 4).
- Không thí nghiệm nữa thì tắt nút vặn sự cố (`RUNBOOK.md` mục 6).

Các bước dưới đây chỉ dùng khi bật Access sau này. Bật rồi thì chạy `smoke-web.sh` với `ACCESS=1`.

`pay.<domain>` mở cho khách trả tiền, nhưng `pay.<domain>/admin` là trang bật sự cố của cổng thanh toán, ảnh hưởng mọi rạp. Trang này đã có mật khẩu riêng; Access là lớp thứ hai.

1. Zero Trust → Access → Applications → Add an application → **Self-hosted**, tên `cinema-chaos`.
2. Application domain: Subdomain `pay`, Domain `<domain>`, **Path `admin`** (gồm mọi đường dẫn bên dưới). Bỏ trống Path thì khách không trả tiền được.
3. Policy Allow theo email của bạn, Session Duration 24 giờ. Thêm một ứng dụng giống vậy cho `grafana.<domain>`, bỏ trống Path.
4. Kiểm ở cửa sổ ẩn danh (kiểm sau khi deploy; trước đó chỉ thấy trang lỗi tunnel):
   - `https://pay.<domain>/admin/chaos` và `https://pay.<domain>/admin/api/chaos` phải gặp trang đăng nhập Access.
   - `https://pay.<domain>/pay/x` thì không: cổng trả lời "Không tìm thấy giao dịch".
5. Thêm một ứng dụng **Self-hosted** nữa, tên `cinema-platform`: Subdomain `platform`, Domain `<domain>`, bỏ trống Path, cùng policy, 24 giờ. Trang này tạo và khóa được mọi rạp. Access chỉ che trang: API của nó vẫn gọi được qua tên miền khác nếu ai có mật khẩu của bạn.
6. Kiểm (sau khi deploy): `https://platform.<domain>` ở cửa sổ ẩn danh gặp trang đăng nhập Access; `https://admin.<domain>` thì không (nhân viên rạp phải vào được).

Phiên Access hết hạn khi đang mở `platform.<domain>`: trang báo mất mạng. Tải lại trang rồi đăng nhập Access lại.

## 5. R2 cho sao lưu Postgres

1. R2 → Create bucket `cinema-pg-backup` (vùng tự động).
2. R2 → Manage API tokens → quyền **Object Read & Write** chỉ bucket này → chép Access Key ID / Secret vào `gcp.env` (`r2-backup.ACCESS_KEY_ID`, `r2-backup.ACCESS_SECRET_KEY`).
3. Ghi `<account-id>` (trên trang R2) vào `charts/cinema-data/values-gcp.yaml` (`postgres.backup.endpointURL`).

## 6. Cài đặt trang

Làm một lần cho `<domain>` trên bảng điều khiển Cloudflare.

| Cài đặt | Đặt | Vì sao |
|---|---|---|
| SSL/TLS → Edge Certificates → `Always Use HTTPS` | bật | khách gõ `http://` được chuyển sang `https://` |
| Caching → Configuration → `Browser Cache TTL` | `Respect Existing Headers` | mặc định 4 giờ ghi đè `Cache-Control` của mình |
| Speed → Optimization → `Rocket Loader` | tắt | chèn script nên bị CSP chặn |
| Web Analytics → tự chèn mã đo (automatic setup) | tắt | chèn script nên bị CSP chặn |
| Security → Bots → `Bot Fight Mode` | tắt | chặn `smoke.sh`, `seed.sh` và luồng thăm dò |

Chưa bật HSTS: tên miền này có thể bị bỏ sau 08/02.
