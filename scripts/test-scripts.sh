#!/usr/bin/env bash
# Kiểm script cinema-infra không cần cụm: chạy khô gcloud, ghim project/context, cờ phát hiện nút chết.
set -u
ROOT=$(cd "$(dirname "$0")/.." && pwd)
fail=0
check() { if eval "$2"; then echo "OK   $1"; else echo "SAI  $1"; fail=1; fi; }
NET=$(DRY_RUN=1 PROJECT=demo bash "$ROOT/gcp/network.sh" 2>&1)
K3S=$(DRY_RUN=1 PROJECT=demo bash "$ROOT/gcp/k3s-install.sh" 2>&1)
TRAEFIK=$(cat "$ROOT/gcp/manifests/traefik-config.yaml")

check "IAP được vào cả SSH (22) lẫn API k3s (6443)" 'grep -q "35.235.240.0/20" <<< "$NET" && grep -q "tcp:6443" <<< "$NET"'
check "gcloud ghim project của script (CLOUDSDK_CORE_PROJECT)" '[ "$(PROJECT=demo bash -c "source \"$ROOT/gcp/config.sh\"; echo \$CLOUDSDK_CORE_PROJECT")" = demo ]'
check "k3s phát hiện nút chết nhanh (node-monitor-grace-period=20s) ở cả 3 nút" '[ "$(grep -c "node-monitor-grace-period=20s" <<< "$K3S")" = 3 ]'
check "Traefik giữ IP nguồn (externalTrafficPolicy: Local) để VM4 được miễn giới hạn" 'grep -q "externalTrafficPolicy: Local" <<< "$TRAEFIK"'
check "Traefik bỏ nhanh pod chết (dialTimeout ngắn)" 'grep -q "dialtimeout=5s" <<< "$TRAEFIK"'
check "không script nào đổi context toàn cục (use-context)" '! grep -rn "use-context" "$ROOT/scripts" "$ROOT/gcp" "$ROOT/monitoring" --include="*.sh" | grep -v "test-scripts.sh" | grep -q .'
check "k3d không tự đổi context của người dùng" 'grep -q -- "--kubeconfig-switch-context=false" "$ROOT/scripts/k3d-up.sh"'
check "mọi helm upgrade ghim --kube-context" '! grep -rn "helm upgrade" "$ROOT/scripts" "$ROOT/gcp" "$ROOT/monitoring" --include="*.sh" | grep -v -- "--kube-context" | grep -v "test-scripts.sh" | grep -q .'
# k3d-pin-ips.sh với docker giả: gắn IP đang có thành IP cố định, từng container một, chờ server sẵn sàng rồi mới sang cái sau.
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
cat > "$TMP/docker" <<'STUB'
#!/bin/bash
echo "$*" >> "$LOG"
case "$1" in
  ps) printf '%s\n' $FAKE_NAMES ;;
  inspect) v="FAKE_$(echo "$2" | tr -- '-' '_')"; echo "${!v}" ;;
  exec) echo ok ;;
esac
STUB
chmod +x "$TMP/docker"
pin() { : > "$TMP/log"; PATH="$TMP:$PATH" LOG="$TMP/log" FAKE_NAMES="$1" "${@:2}" bash "$ROOT/scripts/k3d-pin-ips.sh" >/dev/null 2>&1; cat "$TMP/log"; }
P1=$(pin "k3d-cinema-serverlb k3d-cinema-server-0 k3d-cinema-server-1" \
  env FAKE_k3d_cinema_serverlb="loadbalancer 172.24.0.2 " FAKE_k3d_cinema_server_0="server 172.24.0.3 " FAKE_k3d_cinema_server_1="server 172.24.0.4 ")
check "k3d-pin-ips: gắn đúng IP đang có cho từng container (cả LB)" 'grep -q "network connect --ip 172.24.0.2 k3d-cinema k3d-cinema-serverlb" <<< "$P1" && grep -q "network connect --ip 172.24.0.3 k3d-cinema k3d-cinema-server-0" <<< "$P1" && grep -q "network connect --ip 172.24.0.4 k3d-cinema k3d-cinema-server-1" <<< "$P1"'
check "k3d-pin-ips: server sau chỉ dừng khi server trước đã sẵn sàng (etcd giữ đa số)" '[ "$(grep -nE "^(exec k3d-cinema-server-0|stop k3d-cinema-server-1)" <<< "$P1" | head -1 | cut -d" " -f2)" = k3d-cinema-server-0 ]'
P2=$(pin "k3d-cinema-server-0 k3d-cinema-tools" env FAKE_k3d_cinema_server_0="server 172.24.0.3 172.24.0.3" FAKE_k3d_cinema_tools="noRole 172.24.0.6 ")
check "k3d-pin-ips: đã cố định thì không dừng; bỏ qua container tools" 'grep -q "^inspect k3d-cinema-server-0" <<< "$P2" && ! grep -qE "^(stop|network)" <<< "$P2"'
P3=$(pin "k3d-cinema-server-0 k3d-cinema-serverlb" env FAKE_k3d_cinema_server_0="server 172.24.0.3 172.24.0.3" FAKE_k3d_cinema_serverlb="loadbalancer 172.24.0.2 ")
check "k3d-pin-ips: server đã cố định, chỉ còn LB ⇒ vẫn gắn LB (mảng rỗng với bash 3.2)" 'grep -q "network connect --ip 172.24.0.2 k3d-cinema k3d-cinema-serverlb" <<< "$P3"'
check "k3d-up.sh gọi k3d-pin-ips.sh" 'grep -q "k3d-pin-ips.sh" "$ROOT/scripts/k3d-up.sh"'

# apply-secrets.sh với kubectl giả: create chạy kubectl thật ở chế độ khô (kubeconfig rỗng, không chạm cụm).
S="$TMP/sec"; mkdir -p "$S/bin" "$S/f" "$S/yaml"; : > "$S/kubeconfig"
printf 'PEM-NOI-DUNG\n' > "$S/f/k.pem"; chmod 600 "$S/f/k.pem"
cat > "$S/bin/kubectl" <<'STUB'
#!/bin/bash
[ "$1" = --context ] && shift 2
printf '%s\n' "$*" >> "$S/argv"
case "$1" in
  create)
    for a in "$@"; do case $a in --from-file=*) p=${a#--from-file=}; p=${p#*=}; echo "$(ls -l "$p" | cut -c1-10) $p" >> "$S/perm" ;; esac; done
    n=$3; [ "$2" = secret ] && n=$4
    KUBECONFIG="$S/kubeconfig" "$REAL_KUBECTL" "$@" | tee "$S/yaml/$n" ;;
  apply) cat > /dev/null ;;
esac
STUB
chmod +x "$S/bin/kubectl"
# Khoảng trắng cuối giá trị phải giữ nguyên ⇒ ghi bằng printf, không heredoc.
printf '%s\n' '# bình luận' 's1.@type=kubernetes.io/basic-auth' 's1.A=GIA-tri-1' 's1.B=  hai  khoang  ' 's1.C=x=y=z' \
  "s1.D=\"nhay'kep\"" 's1.E=#khong-phai-comment' 's2.k.pem=@f/k.pem' '_quantri.T=GIA-chi-may' > "$S/t.env"
env REAL_KUBECTL="$(command -v kubectl)" S="$S" PATH="$S/bin:$PATH" bash "$ROOT/scripts/apply-secrets.sh" "$S/t.env" > /dev/null 2>&1
sec() { awk -v k="$2:" '/^data:/{f=1;next} /^[^ ]/{f=0} f&&$1==k{print $2}' "$S/yaml/$1" | base64 --decode; }
check "apply-secrets: giá trị bí mật không nằm trên argv (ps)" '[ -s "$S/argv" ] && ! grep -qE "GIA-tri-1|hai  khoang|x=y=z|nhay|khong-phai-comment|GIA-chi-may" "$S/argv"'
check "apply-secrets: Secret giữ nguyên từng byte (khoảng trắng, nháy, dấu =, #)" '[ "$(sec s1 A)" = GIA-tri-1 ] && [ "$(sec s1 B)" = "  hai  khoang  " ] && [ "$(sec s1 C)" = x=y=z ] && [ "$(sec s1 D)" = "\"nhay'"'"'kep\"" ] && [ "$(sec s1 E)" = "#khong-phai-comment" ] && grep -q "type: kubernetes.io/basic-auth" "$S/yaml/s1"'
check "apply-secrets: khóa @file vẫn đọc từ file; tên _ không vào cụm" 'sec s2 k.pem | cmp -s - "$S/f/k.pem" && [ ! -e "$S/yaml/_quantri" ]'
tmpfiles() { grep -v " $S/f/k.pem$" "$S/perm" | cut -d" " -f2-; }
check "apply-secrets: giá trị đi qua file tạm quyền 600, xoá sau khi chạy" 'tmpfiles | grep -q . && ! grep -v "^-rw------- " "$S/perm" | grep -q . && ! tmpfiles | while read -r p; do [ -e "$p" ] && echo "$p"; done | grep -q .'
# verify-backup.sh với kubectl giả: tên rút gọn (backups, cluster) có thể trúng CRD khác (vd Velero) ⇒ trả rỗng.
B="$TMP/vb"; mkdir -p "$B"
cat > "$B/kubectl" <<'STUB'
#!/bin/bash
[ "$1" = --context ] && shift 2
case "$*" in
  "-n cinema get clusters.postgresql.cnpg.io cinema-pg -o json") echo '{"status":{"conditions":[{"type":"ContinuousArchiving","status":"True"}]}}' ;;
  "-n cinema get backups.postgresql.cnpg.io -o json") printf '{"items":[{"status":{"phase":"completed","stoppedAt":"%s"}}]}\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" ;;
  *) echo '{"items":[]}' ;;
esac
STUB
chmod +x "$B/kubectl"
VB=$(PATH="$B:$PATH" bash "$ROOT/scripts/verify-backup.sh" 2>&1)
check "verify-backup: gọi CRD của CNPG bằng tên đầy đủ (*.postgresql.cnpg.io)" 'grep -q "^PASS" <<< "$VB"'
# Token/khóa người dùng tự điền: CLOUDFLARE.md phải chỉ đúng chỗ script đọc (secrets/gcp.env).
CF=$(cat "$ROOT/gcp/CLOUDFLARE.md")
missing() { while read -r k; do grep -qF "$k" <<< "$CF" || echo "$k"; done; }
check "CLOUDFLARE.md chỉ chỗ điền mọi ô <NGUOI_DUNG_DIEN> của secrets/gcp.env" '! grep "<NGUOI_DUNG_DIEN>" "$ROOT/secrets/gcp.env.example" | cut -d= -f1 | missing | grep -q .'
check "CLOUDFLARE.md không bảo sửa ops/.env (ops/install.sh tự sinh từ secrets/gcp.env)" '! grep -q "ops/\.env" <<< "$CF"'
check "ops/install.sh chỉ đọc khóa có trong secrets/gcp.env.example" '! grep -o "kv [^)]*" "$ROOT/ops/install.sh" | cut -d" " -f2 | while read -r k; do grep -qF "$k=" "$ROOT/secrets/gcp.env.example" || echo "$k"; done | grep -q .'
# set-domain.sh trên cây tạm: sửa values GCP của cả cinema-be và cinema-fe.
W="$TMP/sd"
dom_tree() { # dom_tree <thư mục> <repo…>
  local d=$1 r; shift; mkdir -p "$d/cinema-infra/scripts"; cp "$ROOT/scripts/set-domain.sh" "$d/cinema-infra/scripts/"
  for r in "$@"; do mkdir -p "$d/$r/deploy/values/gcp"; local a=core-api; [ "$r" = cinema-fe ] && a=cinema-admin
    printf '  hosts: [admin.DOMAIN, "*.DOMAIN"]\n' > "$d/$r/deploy/values/gcp/$a.yaml"; printf 'replicas: 2\n' > "$d/$r/deploy/values/gcp/b.yaml"; done
}
dom() { bash "$1/cinema-infra/scripts/set-domain.sh" rapviet.vn 2>&1; }
dom_tree "$W/du" cinema-be cinema-fe
out=$(dom "$W/du"); rc=$?
check "set-domain: sửa cả cinema-be và cinema-fe" '[ $rc = 0 ] && grep -qF "[admin.rapviet.vn, \"*.rapviet.vn\"]" "$W/du/cinema-be/deploy/values/gcp/core-api.yaml" && grep -qF "[admin.rapviet.vn, \"*.rapviet.vn\"]" "$W/du/cinema-fe/deploy/values/gcp/cinema-admin.yaml"'
cp -R "$W/du" "$W/du-truoc"; out=$(dom "$W/du"); rc=$?
check "set-domain: chạy lần hai không đổi gì" '[ $rc = 0 ] && grep -q rapviet "$W/du/cinema-fe/deploy/values/gcp/cinema-admin.yaml" && diff -r "$W/du-truoc" "$W/du" >/dev/null'
for thieu in cinema-fe cinema-be; do
  con=cinema-be; [ $thieu = cinema-be ] && con=cinema-fe
  dom_tree "$W/thieu-$thieu" "$con"
  out=$(dom "$W/thieu-$thieu"); rc=$?
  check "set-domain: thiếu $thieu ⇒ dừng, không repo nào bị sửa" '[ $rc != 0 ] && grep -q "$thieu" <<< "$out" && grep -q DOMAIN "$W/thieu-$thieu/$con"/deploy/values/gcp/c*.yaml'
done

dom_tree "$W/nham" cinema-be cinema-fe; bash "$W/nham/cinema-infra/scripts/set-domain.sh" rapvet.vn >/dev/null 2>&1
out=$(dom "$W/nham"); rc=$?
check "set-domain: chạy lại với tên khác ⇒ thoát 1, in tên đang nằm trong values và cách làm lại" '[ $rc = 1 ] && grep -q "rapvet\.vn" <<< "$out" && grep -q "checkout -- deploy/values/gcp" <<< "$out"'
dom_tree "$W/lech" cinema-be cinema-fe
printf '  hosts: [admin.cu.vn, "*.cu.vn"]\n' > "$W/lech/cinema-be/deploy/values/gcp/core-api.yaml"
out=$(dom "$W/lech"); rc=$?
check "set-domain: một repo đã mang tên khác ⇒ thoát 1" '[ $rc = 1 ] && grep -q "cu\.vn" <<< "$out"'
for d in RapViet.vn DOMAIN; do
  dom_tree "$W/hoa-$d" cinema-be cinema-fe
  out=$(LC_ALL=en_US.UTF-8 bash "$W/hoa-$d/cinema-infra/scripts/set-domain.sh" "$d" 2>&1); rc=$?
  check "set-domain: từ chối chữ hoa '$d' dù locale en_US" '[ $rc = 2 ] && grep -q DOMAIN "$W/hoa-$d/cinema-be/deploy/values/gcp/core-api.yaml"'
done

check ".gitignore chặn file tạm của rotate-secrets" 'git -C "$ROOT" check-ignore -q secrets/.rotate.Ab12Cd'

# rotate-secrets.sh trên file giả; lệnh ngoài bị bọc lại để ghi argv.
R="$TMP/rot"; mkdir -p "$R/bin" "$R/d"
for c in sed awk grep cat mv cp tee perl env openssl mktemp; do
  real=$(command -v $c)
  printf '#!/bin/sh\nprintf "%%s\\n" "%s $*" >> "%s/argv"\nexec "%s" "$@"\n' $c "$R" "$real" > "$R/bin/$c"
done
chmod +x "$R/bin/"*
F="$R/d/s.env"
mau() { # mau <B> <PW> <DUP> — nội dung file, dòng cuối không xuống dòng
  printf '%s\n' '# chú thích a.B=khong-doi' 'a.@type=kubernetes.io/basic-auth' "a.password=$1" 'a.passwordX=GIA-BB' 'aXpassword=GIA-X' \
    'a.EQ=x=y=z' 'a.SP=  hai  khoang  ' 'a.BS=c:\moi\t' "p.PASSWORD=$2" "a.dup.password=$3" '' "a.dup.password=$3"
  printf '%s' 'z.CUOI=khong-xuong-dong'
}
moi() { mau GIA-cu-B 'GIA=cu=PW' GIA-cu-DUP > "$F"; chmod 600 "$F"; : > "$R/argv"; }
rot() { PATH="$R/bin:$PATH" bash "$ROOT/scripts/rotate-secrets.sh" "$@" 2>&1; }
val() { grep "^$1=" "$F" | head -1 | cut -d= -f2-; }
sach() { [ "$(ls -A "$R/d")" = s.env ]; }
nguyen() { mau GIA-cu-B 'GIA=cu=PW' GIA-cu-DUP | cmp -s - "$F" && sach; }
quyen() { [ "$(ls -l "$F" | cut -c1-10)" = -rw------- ]; }
moi; out=$(rot "$F" a.password p.PASSWORD); rc=$?
B=$(val a.password); PW=$(val p.PASSWORD)
check "rotate-secrets: đúng khóa đổi sang 48 ký tự hex, mỗi khóa một giá trị" '[ $rc = 0 ] && grep -qxE "[0-9a-f]{48}" <<< "$B" && grep -qxE "[0-9a-f]{48}" <<< "$PW" && [ "$B" != "$PW" ]'
check "rotate-secrets: dòng khác giữ nguyên từng byte (chú thích, @type, dấu =, khoảng trắng, \\, dòng cuối)" '[ $rc = 0 ] && mau "$B" "$PW" GIA-cu-DUP | cmp -s - "$F"'
check "rotate-secrets: chỉ in tên khóa, không in giá trị cũ lẫn mới" 'grep -q "a\.password" <<< "$out" && grep -q "p\.PASSWORD" <<< "$out" && ! grep -qF -e GIA -e "$B" -e "$PW" <<< "$out"'
check "rotate-secrets: giá trị không nằm trên argv của lệnh nào" 'grep -q "^mv " "$R/argv" && ! grep -qF -e GIA -e "$B" -e "$PW" "$R/argv"'
check "rotate-secrets: file tạm cùng thư mục rồi đổi tên; quyền vẫn 600, không sót file" 'grep -q "^mv .*$R/d/[^ ]* $F$" "$R/argv" && quyen && sach'
moi; out=$(rot "$F" a.dup.password); rc=$?
D=$(val a.dup.password)
check "rotate-secrets: khóa trùng hai dòng ⇒ cả hai cùng một giá trị mới" '[ $rc = 0 ] && grep -qxE "[0-9a-f]{48}" <<< "$D" && mau GIA-cu-B "GIA=cu=PW" "$D" | cmp -s - "$F"'
for k in khong.CO 'a.*' 'a.?' 'a_password' 'a.' '@type'; do
  moi; out=$(rot "$F" a.password "$k"); rc=$?
  check "rotate-secrets: khóa lạ '$k' ⇒ thoát 1, file không đổi" '[ $rc = 1 ] && grep -qF -- "$k" <<< "$out" && nguyen'
done
moi; out=$(rot "$F" a.password=GIA-go-nham); rc=$?
check "rotate-secrets: gõ nhầm KHÓA=giá trị ⇒ thoát 1, không in lại giá trị" '[ $rc = 1 ] && grep -q "SECRET.KEY" <<< "$out" && ! grep -q GIA-go-nham <<< "$out" && nguyen'
moi; cp "$R/bin/mv" "$R/mv.that"
printf '#!/bin/sh\nls -l "$1" | cut -c1-10 > "%s/quyen-tam"\nexit 9\n' "$R" > "$R/bin/mv"
out=$(rot "$F" a.password); rc=$?
check "rotate-secrets: đổi tên lỗi ⇒ file giữ nguyên, file tạm (600) tự xóa" '[ $rc != 0 ] && [ "$(cat "$R/quyen-tam")" = -rw------- ] && nguyen'
cp "$R/mv.that" "$R/bin/mv"
moi; printf '#!/bin/sh\nexit 3\n' > "$R/bin/openssl"
out=$(rot "$F" a.password); rc=$?
check "rotate-secrets: openssl lỗi ⇒ file giữ nguyên" '[ -f "$ROOT/scripts/rotate-secrets.sh" ] && [ $rc != 0 ] && nguyen'
printf '#!/bin/sh\nexec "%s" "$@"\n' "$(command -v openssl)" > "$R/bin/openssl"   # bỏ openssl giả của ca trên
# Chỉ sinh lại mật khẩu/token tự đặt. Khóa lấy từ file mẫu trong git (không đọc thư mục secrets/ trên đĩa).
mau_git() { git -C "$ROOT" show "HEAD:secrets/$1.env.example"; }
for f in k3d gcp; do
  mau_git $f > "$F"; chmod 600 "$F"
  keys=$(mau_git $f | grep '=<rand>$' | cut -d= -f1)
  out=$(rot "$F" $keys); rc=$?
  check "rotate-secrets: mọi khóa <rand> của $f.env.example đều sinh lại được" '[ -n "$keys" ] && [ $rc = 0 ] && ! grep -q "=<rand>$" "$F"'
done
tu_choi() { # tu_choi <dòng> <lý do phải có>
  local k=${1%%=*}
  printf '%s\n' 'a.password=GIA-cu' "$1" > "$F"; cp "$F" "$R/goc"
  out=$(rot "$F" a.password "$k"); rc=$?; ly=$2
  check "rotate-secrets: từ chối '$1', nói lý do, không sửa gì" '[ $rc = 1 ] && grep -qF -- "$k" <<< "$out" && grep -q "$ly" <<< "$out" && ! grep -q GIA- <<< "$out" && cmp -s "$F" "$R/goc" && sach'
}
tu_choi 'r2-backup.ACCESS_KEY_ID=GIA-r2' 'bên ngoài cấp'
tu_choi 'r2-backup.ACCESS_SECRET_KEY=GIA-r2' 'bên ngoài cấp'
tu_choi 'cloudflared-token.TUNNEL_TOKEN=GIA-tn' 'bên ngoài cấp'
tu_choi '_grafana.TUNNEL_TOKEN=GIA-tn' 'bên ngoài cấp'
tu_choi 'pg-owner.@type=kubernetes.io/basic-auth' 'kiểu Secret'
tu_choi 'cinema-jwt.private.pem=@gcp-jwt/private.pem' 'đường dẫn file'
tu_choi 'x.password=@GIA/duong-dan' 'đường dẫn file'
tu_choi 'pg-owner.username=cinema_owner' 'không phải mật khẩu'
tu_choi 'paymock-admin.PAYMOCK_ADMIN_USER=admin' 'không phải mật khẩu'
tu_choi 'core-bootstrap.CINEMA_BOOTSTRAP_PLATFORM_ADMIN_EMAIL=GIA-a@b.vn' 'không phải mật khẩu'
exit $fail
