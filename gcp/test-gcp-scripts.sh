#!/usr/bin/env bash
# Test up.sh (kiểm đầu vào) và kubeconfig.sh trên cây thư mục tạm với ssh/network giả — không gọi GCP.
set -u
SRC=$(cd "$(dirname "$0")/.." && pwd)
fail=0
# gcloud giả mặc định (mọi lệnh lỗi như "không tìm thấy"): không ca nào chạm gcloud thật.
GIA=$(mktemp -d); trap 'rm -rf "$GIA"' EXIT; printf '#!/bin/sh\nexit 1\n' > "$GIA/gcloud"; chmod +x "$GIA/gcloud"; export PATH="$GIA:$PATH"
want() { if eval "$2"; then echo "OK   $1"; else echo "SAI  $1"; echo "$3" | sed 's/^/     /'; fail=1; fi; }
tree() { # tree <thư mục> — bản sao tối thiểu của cinema-infra
  mkdir -p "$1/gcp" "$1/charts/cinema-data" "$1/secrets/gcp-jwt" "$1/scripts"
  cp "$SRC/versions.env" "$1/"; cp "$SRC"/gcp/*.sh "$1/gcp/"
  cp "$SRC/charts/cinema-data/values-gcp.yaml" "$1/charts/cinema-data/"
  echo 'a=1' > "$1/secrets/gcp.env"; touch "$1/secrets/gcp-jwt/private.pem"
  printf '#!/usr/bin/env bash\necho "MẠNG ĐƯỢC GỌI"; exit 7\n' > "$1/gcp/network.sh"; chmod +x "$1/gcp/network.sh"
  printf '#!/bin/sh\nexit 0\n' > "$1/gcp/backup-bucket.sh"; chmod +x "$1/gcp/backup-bucket.sh"
}

values() { # values <thư mục cha> <miền cinema-be> <miền cinema-fe>
  mkdir -p "$1/cinema-be/deploy/values/gcp" "$1/cinema-fe/deploy/values/gcp"
  printf '  hosts: [admin.%s, "*.%s"]\n' "$2" "$2" > "$1/cinema-be/deploy/values/gcp/core-api.yaml"
  printf '  hosts: [admin.%s]\n' "$3" > "$1/cinema-fe/deploy/values/gcp/cinema-admin.yaml"
}
cay() { local w; w=$(mktemp -d); tree "$w/cinema-infra"; values "$w" rapviet.vn rapviet.vn; echo "$w/cinema-infra"; }

# I1: đủ token thì up.sh đi tiếp; còn ô chưa điền thì dừng trước khi tạo gì.
T=$(cay)
out=$(PROJECT=demo bash "$T/gcp/up.sh" 2>&1)
want "up.sh đi tiếp khi gcp.env đã điền đủ" 'grep -q "MẠNG ĐƯỢC GỌI" <<< "$out"' "$out"
T2=$(cay); echo 'x.TUNNEL_TOKEN=<NGUOI_DUNG_DIEN>' >> "$T2/secrets/gcp.env"
printf '#!/bin/sh\necho "KHO ĐƯỢC GỌI"\n' > "$T2/gcp/backup-bucket.sh"
out=$(PROJECT=demo bash "$T2/gcp/up.sh" 2>&1)
want "up.sh dừng khi gcp.env còn ô chưa điền (nói tên ô), chưa tạo kho hay mạng" 'grep -q "NGUOI_DUNG_DIEN>: x.TUNNEL_TOKEN " <<< "$out" && ! grep -q "ĐƯỢC GỌI" <<< "$out"' "$out"
for o in 'x.password=<rand>' 'x.password=' 'x.password=  '; do
  T2=$(cay); echo "$o" >> "$T2/secrets/gcp.env"; printf '#!/bin/sh\necho "KHO ĐƯỢC GỌI"\n' > "$T2/gcp/backup-bucket.sh"
  out=$(PROJECT=demo bash "$T2/gcp/up.sh" 2>&1); rc=$?
  want "up.sh dừng khi gcp.env có '$o', chưa tạo gì" '[ $rc != 0 ] && grep -q "x.password" <<< "$out" && ! grep -q "ĐƯỢC GỌI" <<< "$out"' "$out"
done
T2=$(cay); rm "$T2/secrets/gcp.env"; printf '#!/bin/sh\necho "KHO ĐƯỢC GỌI"\n' > "$T2/gcp/backup-bucket.sh"
out=$(PROJECT=demo bash "$T2/gcp/up.sh" 2>&1); rc=$?
want "up.sh dừng khi chưa có gcp.env, chưa tạo gì" '[ $rc != 0 ] && grep -q "thiếu secrets/gcp.env" <<< "$out" && ! grep -q "ĐƯỢC GỌI" <<< "$out"' "$out"
# Cụm mới + kho còn WAL cụm cũ ⇒ Postgres không bao giờ đẩy được WAL. Cụm đang có (chạy lại up.sh) thì đi tiếp.
T2=$(cay); mkdir -p "$T2/bin"; printf '#!/bin/sh\necho "KHO ĐƯỢC GỌI"\n' > "$T2/gcp/backup-bucket.sh"
cat > "$T2/bin/gcloud" <<'S'
#!/usr/bin/env bash
D=$(cd "$(dirname "$0")/.." && pwd)
case "$*" in
  "compute instances describe cinema-node-1 --zone asia-southeast1-b") [ -e "$D/co-nut-1" ] ;;
  "compute instances describe cinema-node-3 --zone asia-southeast1-c") [ -e "$D/co-nut-3" ] ;;
  "storage ls gs://demo-cinema-pg-backup/cinema-pg/") exit 0 ;;
  *) exit 1 ;;
esac
S
chmod +x "$T2/bin/gcloud"
out=$(PATH="$T2/bin:$PATH" PROJECT=demo bash "$T2/gcp/up.sh" 2>&1); rc=$?
want "up.sh: cụm mới mà kho còn bản sao lưu cũ ⇒ dừng, chỉ cách dời" '[ $rc != 0 ] && grep -q "gcloud storage mv gs://demo-cinema-pg-backup/cinema-pg gs://demo-cinema-pg-backup/cinema-pg-cu-" <<< "$out" && ! grep -q "ĐƯỢC GỌI" <<< "$out"' "$out"
for n in 1 3; do
  touch "$T2/co-nut-$n"; out=$(PATH="$T2/bin:$PATH" PROJECT=demo bash "$T2/gcp/up.sh" 2>&1); rm "$T2/co-nut-$n"
  want "up.sh: còn nút $n (cụm đang sống) thì không bảo dời kho" 'grep -q "MẠNG ĐƯỢC GỌI" <<< "$out" && ! grep -q "storage mv" <<< "$out"' "$out"
done
# DRY_RUN chỉ in lệnh: không đụng ~/.kube/config, không gọi helm/kubectl, không in token.
T2=$(cay); mkdir -p "$T2/bin" "$T2/nha/.kube"; cp "$SRC/gcp/network.sh" "$SRC/gcp/backup-bucket.sh" "$T2/gcp/"
echo '_k3s.K3S_TOKEN=TOKEN-GIA-dry' > "$T2/secrets/gcp.env"
for c in helm kubectl; do printf '#!/bin/sh\necho %s >> "%s/da-goi"\n' "$c" "$T2" > "$T2/bin/$c"; chmod +x "$T2/bin/$c"; done
echo 'cu: 1' > "$T2/nha/.kube/config"
rm "$T2/secrets/gcp-jwt/private.pem"; printf '#!/bin/sh\necho gen-jwt >> "%s/da-goi"\n' "$T2" > "$T2/scripts/gen-jwt.sh"; chmod +x "$T2/scripts/gen-jwt.sh"
out=$(HOME="$T2/nha" PATH="$T2/bin:$PATH" DRY_RUN=1 PROJECT=demo bash "$T2/gcp/up.sh" 2>&1); rc=$?
want "up.sh DRY_RUN=1: in lệnh tạo kho và máy, không đụng kubeconfig, helm, kubectl, không sinh khóa JWT" '[ $rc = 0 ] && grep -q "buckets create" <<< "$out" && grep -q "instances create cinema-ops" <<< "$out" && [ ! -e "$T2/da-goi" ] && [ "$(cat "$T2/nha/.kube/config")" = "cu: 1" ] && ! grep -q "TOKEN-GIA" <<< "$out"' "$out"
out=$(HOME="$T2/nha" PATH="$T2/bin:$PATH" DRY_RUN=1 PROJECT=demo bash "$T2/gcp/kubeconfig.sh" 2>&1); rc=$?
want "kubeconfig.sh DRY_RUN=1: không đụng ~/.kube/config" '[ $rc = 0 ] && [ ! -e "$T2/da-goi" ] && [ "$(cat "$T2/nha/.kube/config")" = "cu: 1" ]' "$out"

# Kho sao lưu: gcloud giả ghi argv; "describe" thành công khi tệp co-<loại> tồn tại; LOI_GAN: số lần gán quyền lỗi trước khi được.
kho_gia() { # kho_gia <cây>
  mkdir -p "$1/bin"
  cat > "$1/bin/gcloud" <<'S'
#!/usr/bin/env bash
D=$(cd "$(dirname "$0")/.." && pwd)
printf '%s\n' "$*" >> "$D/argv"
case "$*" in
  *"service-accounts describe"*) [ -e "$D/co-sa" ] ;;
  *"buckets describe"*|*"instances describe"*) [ -e "$D/co-kho" ] ;;
  *"storage rm"*) [ ! -e "$D/loi-xoa-kho" ] ;;
  *"instances delete"*) [ ! -e "$D/loi-xoa" ] ;;
  *add-iam-policy-binding*) n=$(cat "$D/loi" 2>/dev/null || echo 0); [ "$n" -gt 0 ] && { echo $((n - 1)) > "$D/loi"; echo "does not exist" >&2; exit 1; }; exit 0 ;;
esac
S
  printf '#!/bin/sh\nexit 0\n' > "$1/bin/sleep"; chmod +x "$1/bin/"*
}
SA=cinema-node@demo.iam.gserviceaccount.com; KHO=gs://demo-cinema-pg-backup
T5=$(mktemp -d); tree "$T5"; cp "$SRC/gcp/backup-bucket.sh" "$T5/gcp/" 2>/dev/null; kho_gia "$T5"
taokho() { PATH="$T5/bin:$PATH" YES=1 PROJECT=demo bash "$T5/gcp/backup-bucket.sh" 2>&1; }
out=$(taokho); rc=$?; A=$(cat "$T5/argv" 2>/dev/null)
want "backup-bucket: tạo tài khoản dịch vụ và kho riêng tư ở Singapore" '[ $rc = 0 ] && grep -q "service-accounts create cinema-node " <<< "$A" && grep "buckets create $KHO " <<< "$A" | grep -- "--location=asia-southeast1" | grep -- "--uniform-bucket-level-access" | grep -- "--public-access-prevention" | grep -q -- "--soft-delete-duration=0" && grep "services enable" <<< "$A" | grep "iam.googleapis.com" | grep -q "storage.googleapis.com"' "$out; $A"
want "backup-bucket: chỉ cấp quyền trên đúng kho này, không cấp trên cả project" '[ "$(grep -c "buckets add-iam-policy-binding $KHO .*--member=serviceAccount:$SA" <<< "$A")" = 2 ] && grep -q -- "--role=roles/storage.objectAdmin" <<< "$A" && grep -q -- "--role=roles/storage.legacyBucketReader" <<< "$A" && ! grep -q "projects add-iam-policy-binding" <<< "$A"' "$A"
: > "$T5/argv"; touch "$T5/co-sa" "$T5/co-kho"; out=$(taokho); rc=$?
want "backup-bucket: chạy lại không tạo trùng" '[ $rc = 0 ] && ! grep -qE "(service-accounts|buckets) create" "$T5/argv" && [ "$(grep -c add-iam-policy-binding "$T5/argv")" = 2 ]' "$out; $(cat "$T5/argv")"
: > "$T5/argv"; echo 2 > "$T5/loi"; out=$(taokho); rc=$?
want "backup-bucket: tài khoản mới tạo chưa kịp nhận quyền ⇒ thử lại" '[ $rc = 0 ] && [ "$(grep -c add-iam-policy-binding "$T5/argv")" = 4 ]' "$out"
echo 99 > "$T5/loi"; out=$(taokho); rc=$?; rm -f "$T5/loi"
want "backup-bucket: mãi không gán được quyền ⇒ báo lỗi, không im lặng" '[ $rc != 0 ] && grep -q "quyền" <<< "$out"' "$out"
out=$(DRY_RUN=1 PROJECT=demo bash "$T5/gcp/vms.sh" 2>&1)
want "vms.sh: ba nút k3s dùng tài khoản dịch vụ riêng chỉ có phạm vi lưu trữ, VM4 (Grafana) không có tài khoản nào" '[ "$(grep "create cinema-node-" <<< "$out" | grep -c -- "--service-account $SA --scopes storage-rw")" = 3 ] && grep "create cinema-ops" <<< "$out" | grep -q -- "--no-service-account --no-scopes"' "$out"
xoa() { : > "$T5/argv"; printf "$1" | PATH="$T5/bin:$PATH" PROJECT=demo bash "$T5/gcp/destroy.sh" 2>&1; }
out=$(xoa 'cinema\n\n'); rc=$?
want "destroy.sh: mặc định giữ kho sao lưu, in tên kho" '[ $rc = 0 ] && grep -q "networks delete" "$T5/argv" && ! grep -q "storage rm" "$T5/argv" && grep -q "$KHO" <<< "$out"' "$out"
out=$(xoa 'cinema\nxoa\n'); rc=$?
want "destroy.sh: gõ xoa thì xóa kho sao lưu và tài khoản dịch vụ" '[ $rc = 0 ] && grep -q "storage rm --recursive $KHO" "$T5/argv" && grep -q "service-accounts delete $SA" "$T5/argv"' "$out; $(cat "$T5/argv")"
out=$(xoa 'cinema\n'); rc=$?
want "destroy.sh: hết đầu vào ở câu hỏi kho ⇒ giữ kho, vẫn chạy xong" '[ $rc = 0 ] && ! grep -q "storage rm" "$T5/argv" && grep -q "giữ kho" <<< "$out"' "$out"
for l in loi-xoa loi-xoa-kho; do touch "$T5/$l"; out=$(xoa 'cinema\nxoa\n'); rc=$?; rm "$T5/$l"
  want "destroy.sh ($l): lệnh xóa lỗi ⇒ thoát lỗi, không báo đã xóa, vẫn chạy nốt các lệnh xóa khác" '[ $rc != 0 ] && grep -q "lệnh xóa lỗi" <<< "$out" && ! grep -q "^đã xóa$" <<< "$out" && grep -q "networks delete" "$T5/argv" && grep -q "storage rm" "$T5/argv"' "$out"; done
out=$(xoa 'khong\n'); rc=$?
want "destroy.sh: không gõ cinema thì không xóa gì" '[ $rc != 0 ] && ! grep -q delete "$T5/argv" && ! grep -q "storage rm" "$T5/argv"' "$out"
rm -rf "$T5"

# I5: dựng lại cụm (CA mới) ⇒ context cinema-gcp nhận CA mới; context đang dùng của người dùng giữ nguyên.
T3=$(mktemp -d); tree "$T3"; H=$(mktemp -d); mkdir -p "$H/.kube"
cat > "$H/.kube/config" <<'K'
apiVersion: v1
kind: Config
current-context: work
clusters:
- {name: work, cluster: {server: "https://work:6443", certificate-authority-data: V09SSw==}}
- {name: cinema-gcp, cluster: {server: "https://localhost:16443", certificate-authority-data: T0xE}}
users:
- {name: work, user: {token: w}}
- {name: cinema-gcp, user: {client-certificate-data: T0xE, client-key-data: T0xE}}
contexts:
- {name: work, context: {cluster: work, user: work}}
- {name: cinema-gcp, context: {cluster: cinema-gcp, user: cinema-gcp}}
K
cat > "$T3/gcp/ssh.sh" <<'S'
#!/usr/bin/env bash
cat <<'Y'
apiVersion: v1
clusters:
- cluster:
    certificate-authority-data: TkVX
    server: https://127.0.0.1:6443
  name: default
contexts:
- context:
    cluster: default
    user: default
  name: default
current-context: default
kind: Config
preferences: {}
users:
- name: default
  user:
    client-certificate-data: TkVX
    client-key-data: TkVX
Y
S
chmod +x "$T3/gcp/ssh.sh"
out=$(HOME="$H" PROJECT=demo bash "$T3/gcp/kubeconfig.sh" 2>&1)
ca=$(HOME="$H" kubectl config view --raw -o jsonpath='{.clusters[?(@.name=="cinema-gcp")].cluster.certificate-authority-data}' 2>&1)
cert=$(HOME="$H" kubectl config view --raw -o jsonpath='{.users[?(@.name=="cinema-gcp")].user.client-certificate-data}' 2>&1)
srv=$(HOME="$H" kubectl config view -o jsonpath='{.clusters[?(@.name=="cinema-gcp")].cluster.server}' 2>&1)
cur=$(HOME="$H" kubectl config current-context 2>&1)
want "kubeconfig.sh thay CA + chứng chỉ của cinema-gcp bằng bản mới" '[ "$ca" = TkVX ] && [ "$cert" = TkVX ]' "ca=$ca cert=$cert; $out"
want "kubeconfig.sh trỏ cinema-gcp về đường hầm localhost:16443" '[ "$srv" = https://localhost:16443 ]' "srv=$srv"
want "kubeconfig.sh giữ context đang dùng (work)" '[ "$cur" = work ]' "cur=$cur"
want "kubeconfig.sh giữ context work" 'HOME="$H" kubectl config get-contexts work >/dev/null 2>&1' ""
rm -rf "$T" "$T2" "$T3" "$H"

# VM giả: ssh.sh chạy lệnh "từ xa" ngay tại máy (HOME riêng); sudo/curl giả ghi argv vào vm/argv.
vm() { # vm <cây>
  mkdir -p "$1/vm/home" "$1/vm/bin" "$1/vm/root/etc/rancher/k3s"
  echo 'apiVersion: v1' > "$1/vm/root/etc/rancher/k3s/k3s.yaml"
  cat > "$1/gcp/ssh.sh" <<'S'
#!/usr/bin/env bash
VM=$(cd "$(dirname "$0")/../vm" && pwd); export VM; shift
cd "$VM/home" && HOME="$VM/home" PATH="$VM/bin:$PATH" bash -c "$*"
S
  # sudo giả: đổi /etc/rancher sang thư mục giả, nhận VAR=giá trị như sudo thật.
  cat > "$1/vm/bin/sudo" <<'S'
#!/usr/bin/env bash
printf 'sudo %s\n' "$*" >> "$VM/argv"
a=(); for x in "$@"; do a+=("${x//\/etc\/rancher/$VM/root/etc/rancher}"); done
exec env "${a[@]}"
S
  cat > "$1/vm/bin/curl" <<'S'
#!/usr/bin/env bash
printf 'curl %s\n' "$*" >> "$VM/argv"
case "$*" in
  *api.github.com*) echo '{"tag_name":"v9.9.9"}' ;;
  *get.k3s.io*) cat "$VM/installer" ;;
  *) while [ $# -gt 0 ]; do [ "$1" = -o ] && echo tarball > "$2"; shift; done ;;
esac
S
  # Installer k3s giả: ghi biến token nhận được.
  cat > "$1/vm/installer" <<'S'
printf 'K3S_TOKEN=%s K3S_TOKEN_FILE=%s\n' "${K3S_TOKEN:-}" "${K3S_TOKEN_FILE:-}" >> "$VM/installer.log"
S
  chmod +x "$1/gcp/ssh.sh" "$1/vm/bin/"*
}

# M18: token k3s không lên argv/log sudo trên VM; installer đọc token từ file 600.
T=$(mktemp -d); tree "$T"; vm "$T"; TOK=TOKEN-GIA-de-nhan-ra-k3s
echo "_k3s.K3S_TOKEN=$TOK" > "$T/secrets/gcp.env"
out=$(YES=1 PROJECT=demo bash "$T/gcp/k3s-install.sh" 2>&1)
want "k3s-install: token không nằm trên argv nào trên VM" 'grep -q "sh -s - server" "$T/vm/argv" && ! grep -q "$TOK" "$T/vm/argv"' "$out"
TF="$T/vm/root/etc/rancher/k3s/cluster-token"
want "k3s-install: installer cả 3 nút đọc token từ file quyền 600 (K3S_TOKEN_FILE)" '! grep -q "K3S_TOKEN=[^ ]" "$T/vm/installer.log" && [ "$(grep -c "K3S_TOKEN_FILE=.*/etc/rancher/k3s/cluster-token$" "$T/vm/installer.log")" = 3 ] && printf "%s" "$TOK" | cmp -s - "$TF" && [ "$(ls -l "$TF" | cut -c1-10)" = -rw------- ]' "$(cat "$T/vm/installer.log" 2>&1)"
rm -rf "$T"
# M7: runner-install ghim bản runner (sha256) và chạy lại được. config.sh/svc.sh giả lỗi khi chạy lại như bản thật.
runner_vm() { # runner_vm <cây>
  vm "$1"
  printf '#!/bin/sh\necho helm\n' > "$1/vm/bin/helm"
  cat > "$1/vm/bin/sha256sum" <<'S'
#!/usr/bin/env bash
printf 'sha256sum %s <%s>\n' "$*" "$(cat)" >> "$VM/argv"
[ -z "${SHA_FAIL:-}" ]
S
  cat > "$1/vm/bin/tar" <<'S'
#!/usr/bin/env bash
printf 'tar %s\n' "$*" >> "$VM/argv"
cat > config.sh <<'C'
#!/usr/bin/env bash
printf 'config %s\n' "$*" >> "$VM/argv"
[ -f .runner ] && { echo "Cannot configure the runner because it is already configured"; exit 1; }
echo '{}' > .runner
printf '#!/usr/bin/env bash\nprintf "svc %%s\\n" "$*" >> "$VM/argv"\n[ "$1" != install ] || [ ! -f .service ] || { echo "Failed: error: exists"; exit 1; }\n[ "$1" != install ] || echo svc > .service\n' > svc.sh
chmod +x svc.sh
C
chmod +x config.sh
S
  chmod +x "$1/vm/bin/"*
}
runner() { printf 'REG-TOKEN\n' | VM="$1/vm" PATH="$1/vm/bin:$PATH" PROJECT=demo bash "$1/gcp/runner-install.sh" owner/cinema-be 2>&1; }
RV=$(grep '^GH_RUNNER_VERSION=' "$SRC/versions.env" | cut -d= -f2); RS=$(grep '^GH_RUNNER_SHA256=' "$SRC/versions.env" | cut -d= -f2)
T=$(mktemp -d); tree "$T"; runner_vm "$T"; A="$T/vm/argv"
out1=$(runner "$T"); rc1=$?
out2=$(runner "$T"); rc2=$?
want "runner-install: tải bản ghim ở versions.env, kiểm sha256 trước khi giải nén" '[ -n "$RV" ] && [ -n "$RS" ] && grep -q "releases/download/v${RV#v}/actions-runner-linux-x64-${RV#v}.tar.gz" "$A" && ! grep -q "releases/latest" "$A" && grep -q "^sha256sum -c - <$RS  r.tgz>$" "$A" && [ "$(grep -E "^(sha256sum|tar) " "$A" | head -1 | cut -d" " -f1)" = sha256sum ]' "RV=$RV; $out1"
want "runner-install: chạy lần 2 không lỗi, không cấu hình/cài service lại" '[ $rc1 = 0 ] && [ $rc2 = 0 ] && [ "$(grep -c "^config " "$A")" = 1 ] && [ "$(grep -c "^svc install" "$A")" = 1 ] && [ "$(grep -c "^svc start" "$A")" = 2 ]' "$out2"
T2=$(mktemp -d); tree "$T2"; runner_vm "$T2"
out=$(SHA_FAIL=1 runner "$T2"); rc=$?
want "runner-install: sha256 sai ⇒ dừng, không giải nén, không cấu hình" '[ $rc != 0 ] && ! grep -qE "^(tar|config) " "$T2/vm/argv"' "$out"
rm -rf "$T" "$T2"
T=$(mktemp -d); tree "$T"; runner_vm "$T"
o1=$(runner "$T"); r1=$?
o2=$(printf 'REG-TOKEN\n' | PATH="$T/vm/bin:$PATH" PROJECT=demo bash "$T/gcp/runner-install.sh" owner/cinema-fe 2>&1); r2=$?
want "runner-install: hai repo trên cùng VM ⇒ mỗi repo một lần cấu hình và cài dịch vụ" '[ $r1 = 0 ] && [ $r2 = 0 ] && [ "$(grep -c "^config " "$T/vm/argv")" = 2 ] && [ "$(grep -c "^svc install" "$T/vm/argv")" = 2 ] && [ -f "$T/vm/home/actions-runner/.service" ] && [ -f "$T/vm/home/actions-runner-cinema-fe/.service" ]' "$o1; $o2"
rm -rf "$T"
# M9: gcloud là script bọc (tiến trình con giữ cổng 16443) ⇒ tunnel.sh stop phải giết cả nhóm tiến trình.
T=$(mktemp -d); mkdir -p "$T/bin" "$T/home"
printf '#!/usr/bin/env bash\nsleep 300 &\necho $! > "$HOME/con.pid"\nwait\n' > "$T/bin/gcloud"
printf '#!/bin/sh\nexit 0\n' > "$T/bin/kubectl"
chmod +x "$T/bin/"*
tun() { HOME="$T/home" PATH="$T/bin:$PATH" PROJECT=demo bash "$SRC/gcp/tunnel.sh" "$@" 2>&1; }
out=$(tun start)
for _ in 1 2 3 4 5 6 7 8 9 10; do [ -s "$T/home/con.pid" ] && break; sleep 0.2; done
con=$(cat "$T/home/con.pid" 2>/dev/null)
out="$out; $(tun stop)"; sleep 0.5
want "tunnel.sh stop giết cả tiến trình con của gcloud (không còn tiến trình mồ côi giữ cổng)" '[ -n "$con" ] && ! kill -0 "$con" 2>/dev/null' "con=$con; $out"
[ -z "$con" ] || kill "$con" 2>/dev/null
rm -rf "$T"
# Runner cho hai repo: thư mục riêng, cinema-be giữ chỗ cũ.
T=$(mktemp -d); tree "$T"
kho() { echo | DRY_RUN=1 PROJECT=demo bash "$T/gcp/runner-install.sh" "$1" 2>&1; }
be=$(kho chu/cinema-be); fe=$(kho chu/cinema-fe)
want "runner-install: cinema-be vẫn ở ~/actions-runner" 'grep -qF "mkdir -p ~/actions-runner && cd ~/actions-runner" <<< "$be" && ! grep -q "actions-runner-cinema" <<< "$be"' "$be"
want "runner-install: cinema-fe ở ~/actions-runner-cinema-fe, cùng nhãn cinema-gcp" 'grep -qF "mkdir -p ~/actions-runner-cinema-fe && cd ~/actions-runner-cinema-fe" <<< "$fe" && grep -q -- "--url https://github.com/chu/cinema-fe .*--name cinema-node-1 --labels cinema-gcp" <<< "$fe"' "$fe"
want "runner-install: câu cuối đúng repo, không bảo tick service cho giao diện" 'tail -1 <<< "$fe" | grep -q "chu/cinema-fe" && ! tail -1 <<< "$fe" | grep -q "service"' "$(tail -1 <<< "$fe")"
for r in cinema-be chu/ /cinema-be a/b/c "chu/x;id" 'chu/$(id)' "chu/a b" "chu/.." "chu/."; do
  out=$(kho "$r"); rc=$?
  want "runner-install: từ chối '$r'" '[ $rc != 0 ] && grep -q "không hợp lệ" <<< "$out" && ! grep -q "dry-run" <<< "$out"' "$out"
done
rm -rf "$T"

# VM4: Prometheus (nobody), Loki (10001), Grafana (472) phải đọc được cấu hình; chỉ .env kín. Script chờ cả ba sẵn sàng.
W=$(cay); OPS=$(dirname "$W")/may-ops; mkdir -p "$OPS/bin" "$OPS/home"; cp -R "$SRC/ops" "$W/"
xattr -w user.thu 1 "$W/ops/prometheus.yml" 2>/dev/null || true
printf '_grafana.ADMIN_PASSWORD=MK-GIA\n_grafana.TUNNEL_TOKEN=TK-GIA\n' > "$W/secrets/gcp.env"
cat > "$W/gcp/ssh.sh" <<S
#!/usr/bin/env bash
cat > "$OPS/ops.tgz"; umask 022; HOME="$OPS/home" PATH="$OPS/bin:\$PATH" bash -c "\$2" < "$OPS/ops.tgz"
S
printf '#!/bin/sh\nexec "$@"\n' > "$OPS/bin/sudo"; printf '#!/bin/sh\nexit 0\n' | tee "$OPS/bin/k6" > "$OPS/bin/sleep"
printf '#!/bin/sh\n[ "$1" != inspect ] || echo 172.18.0.9\n' > "$OPS/bin/docker"
printf '#!/bin/sh\ncase "$*" in *"$(cat "%s/hong" 2>/dev/null || echo khong-hong)"*) exit 7 ;; esac\n' "$OPS" > "$OPS/bin/curl"; chmod +x "$W/gcp/ssh.sh" "$OPS"/bin/*
out=$(bash "$W/ops/install.sh" 2>&1); rc=$?
kin=$(find "$OPS/home/ops" ! -name .env ! -perm -004; find "$OPS/home/ops" -type d ! -perm -005)
want "ops/install: container khác tài khoản đọc được mọi file cấu hình" '[ $rc = 0 ] && [ -f "$OPS/home/ops/prometheus.yml" ] && [ -z "$kin" ]' "$out $kin"
want "ops/install: .env có mật khẩu thì chỉ chủ đọc được" '[ -n "$(find "$OPS/home/ops/.env" -perm 600)" ] && grep -q MK-GIA "$OPS/home/ops/.env"' "$out"
rac=$(python3 -c 'import sys,tarfile; print(*[n for n in tarfile.open(sys.argv[1]).getnames() if "/._" in n])' "$OPS/ops.tgz")
want "ops/install: không gửi kèm file ._ của macOS" '[ -z "$rac" ]' "$rac"
for u in 10.10.0.20:9090 10.10.0.20:3100 172.18.0.9:3000; do
  echo "$u" > "$OPS/hong"; out=$(bash "$W/ops/install.sh" 2>&1); rc=$?
  want "ops/install: riêng $u không lên ⇒ dừng, nói rõ" '[ $rc != 0 ] && grep -q "chưa sẵn sàng" <<< "$out"' "$out"
done
rm "$OPS/hong" "$OPS/ops.tgz"; printf '_grafana.TUNNEL_TOKEN=TK-GIA\n' > "$W/secrets/gcp.env"
out=$(bash "$W/ops/install.sh" 2>&1); rc=$?
want "ops/install: thiếu mật khẩu Grafana ⇒ dừng trước khi gửi (rỗng thì Grafana nhận admin/admin)" '[ $rc != 0 ] && [ ! -e "$OPS/ops.tgz" ] && grep -q "_grafana.ADMIN_PASSWORD" <<< "$out"' "$out"
rm -rf "$(dirname "$W")"

# harden-system: CoreDNS mỗi nút một bản, bật tắt máy vẫn vậy. kubectl giả đọc danh sách pod từ file, "delete" đổi sang danh sách sau.
H=$(cay); mkdir -p "$H/bin" "$H/gcp/manifests"; cp "$SRC/gcp/manifests/traefik-config.yaml" "$H/gcp/manifests/"
printf '#!/bin/sh\ncat >/dev/null\n' > "$H/gcp/ssh.sh"
cat > "$H/bin/kubectl" <<'S'
#!/usr/bin/env bash
D=$(cd "$(dirname "$0")/.." && pwd); printf '%s\n' "$*" >> "$D/argv"
case "$*" in
  *"get pods"*) cat "$D/pod" ;;
  *"delete pod"*) cp "$D/pod-sau" "$D/pod" ;;
  *"patch deployment coredns"*) while [ $# -gt 1 ]; do [ "$1" = -p ] && printf '%s' "$2" > "$D/va.json"; shift; done ;;
esac
S
chmod +x "$H/bin/kubectl" "$H/gcp/ssh.sh"
pods() { # pods <nút>=<tên>[=<giờ xóa>[=<trạng thái>]]...
  printf '%s\n' "$@" | jq -Rn '{items: [inputs | split("=") | {metadata: ({name: .[1]} + if (.[2] // "") != "" then {deletionTimestamp: .[2]} else {} end), spec: {nodeName: .[0]}, status: {phase: (.[3] // "Running")}}]}'
}
hard() { : > "$H/argv"; PATH="$H/bin:$PATH" PROJECT=demo bash "$H/gcp/harden-system.sh" 2>&1; }
pods n3=a n2=b n1=c n1=cu=2026 n1=hong==Failed > "$H/pod"; out=$(hard); rc=$?
want "harden-system: chỉ vá mục k3s không tự đặt lại, nếu không thì mỗi lần bật máy CoreDNS lại bị thay bản" \
  '[ $rc = 0 ] && jq -e ".spec.replicas == 3 and (.spec.template.spec | keys) == [\"affinity\"]" "$H/va.json" >/dev/null' "$out $(cat "$H/va.json")"
want "harden-system: đã mỗi nút một bản (không tính bản đang tắt hay đã hỏng) ⇒ không xóa bản nào" \
  'grep -q -- "--context cinema-gcp -n kube-system get pods -l k8s-app=kube-dns " "$H/argv" && ! grep -q "delete pod" "$H/argv"' "$(cat "$H/argv")"
pods n3=a n2=b n2=c > "$H/pod"; pods n3=a n2=b n1=d > "$H/pod-sau"; out=$(hard); rc=$?
want "harden-system: hai bản dồn một nút ⇒ xóa đúng một bản thừa rồi chờ bản thay thế" \
  '[ $rc = 0 ] && [ "$(grep -c "delete pod" "$H/argv")" = 1 ] && grep -qE "delete pod [bc]$" "$H/argv" && sed -n "/delete pod/,\$p" "$H/argv" | grep -q "rollout status"' "$out $(cat "$H/argv")"
pods n3=a n2=b n2=c > "$H/pod"; cp "$H/pod" "$H/pod-sau"; out=$(hard); rc=$?
want "harden-system: xóa rồi vẫn dồn ⇒ thoát lỗi, nói rõ" '[ $rc != 0 ] && grep -q "dồn hai bản vào một nút" <<< "$out"' "$out"
out=$(DRY_RUN=1 hard); rc=$?
want "harden-system DRY_RUN=1: chỉ in lệnh, không gọi kubectl" '[ $rc = 0 ] && [ ! -s "$H/argv" ] && grep -q "patch deployment coredns" <<< "$out"' "$out $(cat "$H/argv")"
rm -rf "$(dirname "$H")"

# up.sh chạy hết (mọi bước giả): câu cuối nhắc cả hai repo, backend trước.
T=$(cay); mkdir -p "$T/bin" "$T/monitoring" "$T/ops"
for f in gcp/backup-bucket gcp/network gcp/vms gcp/k3s-install gcp/kubeconfig gcp/tunnel gcp/harden-system monitoring/install ops/install \
  scripts/apply-secrets scripts/verify-gcp-cluster scripts/verify-postgres scripts/verify-redis bin/helm bin/kubectl; do
  printf '#!/bin/sh\nexit 0\n' > "$T/$f.sh"; chmod +x "$T/$f.sh"
done
mv "$T/bin/helm.sh" "$T/bin/helm"; mv "$T/bin/kubectl.sh" "$T/bin/kubectl"
printf '#!/bin/sh\necho "$*" >> "%s/helm.argv"\n' "$T" > "$T/bin/helm"
printf '#!/bin/sh\necho kho >> "%s/thu-tu"\n' "$T" > "$T/gcp/backup-bucket.sh"; printf '#!/bin/sh\necho may >> "%s/thu-tu"\n' "$T" > "$T/gcp/vms.sh"
out=$(PATH="$T/bin:$PATH" PROJECT=demo IMAGE_REGISTRY= TAG= bash "$T/gcp/up.sh" 2>&1); rc=$?
cuoi=$(tail -1 <<< "$out")
want "up.sh: câu cuối nhắc cinema-be trước, cinema-fe sau" '[ $rc = 0 ] && grep -q "cinema-be.*cinema-fe" <<< "$cuoi"' "$out"
want "up.sh: tạo kho sao lưu trước khi tạo máy, chỉ helm tới đúng kho của project" '[ "$(tr "\n" " " < "$T/thu-tu")" = "kho may " ] && grep "install cinema-data " "$T/helm.argv" | grep -q -- "--set-string postgres.backup.destinationPath=gs://demo-cinema-pg-backup/cinema-pg"' "$(cat "$T/helm.argv" "$T/thu-tu")"
printf '#!/bin/sh\ncase "$*" in *ContinuousArchiving*) exit 1 ;; esac\n' > "$T/bin/kubectl"
out2=$(PATH="$T/bin:$PATH" PROJECT=demo IMAGE_REGISTRY= TAG= bash "$T/gcp/up.sh" 2>&1); rc2=$?
want "up.sh: WAL không đẩy được ⇒ báo sao lưu chưa chạy, thoát lỗi" '[ $rc2 != 0 ] && tail -1 <<< "$out2" | grep -q "sao lưu"' "$out2"
printf '#!/bin/sh\nexit 0\n' > "$T/bin/kubectl"
want "up.sh: không gợi ý một TAG chung cho cả bốn dịch vụ" '! grep -q "TAG=" <<< "$out"' "$out"
# Tên miền chưa điền hoặc lệch ⇒ dừng trước bước tạo tài nguyên đầu tiên (network.sh).
for ca in "DOMAIN rapviet.vn" "rapviet.vn DOMAIN" "rapviet.vn rapvet.vn"; do
  values "$T/.." ${ca% *} ${ca#* }
  printf '#!/bin/sh\necho "MẠNG ĐƯỢC GỌI"; exit 7\n' > "$T/gcp/network.sh"
  out=$(PATH="$T/bin:$PATH" PROJECT=demo bash "$T/gcp/up.sh" 2>&1); rc=$?
  want "up.sh: values be/fe = $ca ⇒ dừng trước khi tạo tài nguyên" '[ $rc != 0 ] && grep -q "set-domain" <<< "$out" && ! grep -q "MẠNG ĐƯỢC GỌI" <<< "$out"' "$out"
done
rm -rf "$T"

# verify-gcp-cluster.sh: đồng hồ ba nút. ssh giả chạy đúng lệnh "từ xa" với date/timedatectl giả.
T=$(mktemp -d); tree "$T"; mkdir -p "$T/bin" "$T/nut"
cp "$SRC/scripts/verify-gcp-cluster.sh" "$T/scripts/"
cat > "$T/bin/kubectl" <<'S'
#!/usr/bin/env bash
case "$*" in
  *"get nodes"*) jq -n '{items: [range(1;4) | {metadata: {name: "cinema-node-\(.)", labels: {"node-role.kubernetes.io/etcd": "true"}}, status: {conditions: [{type: "Ready", status: "True"}]}}]}' ;;
  *"get pods"*) jq -n '{items: [range(1;4) | {spec: {nodeName: "cinema-node-\(.)"}, status: {conditions: [{type: "Ready", status: "True"}]}}]}' ;;
esac
S
cat > "$T/nut/date" <<'S'
#!/usr/bin/env bash
[ "$*" = "+%s.%N" ] && jq -n "now + ${SKEW:-0}"
S
cat > "$T/nut/timedatectl" <<'S'
#!/usr/bin/env bash
[ "$*" = "show -p NTPSynchronized --value" ] && echo "${SYNC:-yes}"
S
# TRE: trễ trước khi lệnh chạy trên nút (bắt tay SSH qua IAP); DUOI: trễ sau khi lệnh đã chạy xong.
cat > "$T/gcp/ssh.sh" <<'S'
#!/usr/bin/env bash
vm=$1; shift; n=${vm##*-}
skew=SKEW_$n; sync=SYNC_$n; tre=TRE_$n; duoi=DUOI_$n; loi=LOI_$n
[ -z "${!loi:-}" ] || exit 255
case "$*" in *curl*) echo 404; exit 0 ;; esac
sleep "${!tre:-0}"
echo "cảnh báo vặt của gcloud"
PATH="$(cd "$(dirname "$0")/../nut" && pwd):$PATH" SKEW="${!skew:-0}" SYNC="${!sync:-yes}" bash -c "$*"
sleep "${!duoi:-0}"
S
chmod +x "$T/bin/"* "$T/nut/"* "$T/gcp/ssh.sh"
dongho() { env "$@" PATH="$T/bin:$PATH" PROJECT=demo bash "$T/scripts/verify-gcp-cluster.sh" 2>&1; }
ktra() { # ktra <tên> <qua|hong> <chuỗi phải có> <biến…>
  local ten=$1 mong=$2 co=$3; shift 3
  out=$(dongho X=1 "$@"); rc=$?
  if [ "$mong" = qua ]; then want "$ten" '[ $rc = 0 ] && grep -q "^PASS" <<< "$out" && grep -q "đồng hồ" <<< "$out"' "$out"
  else want "$ten" '[ $rc != 0 ] && grep -q "^FAIL: .*$co" <<< "$out" && ! grep -q "^PASS" <<< "$out"' "$out"; fi
}
ktra "đồng hồ: ba nút khớp ⇒ qua" qua -
ktra "đồng hồ: SSH chậm trước khi lệnh chạy không bị tính là lệch" qua - TRE_2=2
ktra "đồng hồ: SSH chậm sau khi lệnh chạy không bị tính là lệch" qua - DUOI_2=3
ktra "đồng hồ: lệch 0,4 giây ⇒ qua" qua - SKEW_2=0.4
ktra "đồng hồ: một nút nhanh 3 giây ⇒ FAIL có tên nút" hong "cinema-node-2" SKEW_2=3
ktra "đồng hồ: một nút chậm 3 giây ⇒ FAIL có tên nút" hong "cinema-node-3" SKEW_3=-3
ktra "đồng hồ: lệch nhau 1,4 giây (hai phía) ⇒ FAIL" hong "lệch" SKEW_1=0.7 SKEW_3=-0.7
ktra "đồng hồ: chưa đồng bộ NTP ⇒ FAIL có tên nút" hong "cinema-node-3.*NTPSynchronized=no" SYNC_3=no
ktra "đồng hồ: không SSH được ⇒ FAIL có tên nút" hong "cinema-node-2" LOI_2=1
ktra "đồng hồ: VM4 tắt vẫn kiểm được đồng hồ" hong "cinema-node-2" LOI_ops=1 SKEW_2=5
ktra "VM4 tắt, đồng hồ khớp ⇒ FAIL nói rõ VM4" hong "VM4" LOI_ops=1
rm -rf "$T"
exit $fail
