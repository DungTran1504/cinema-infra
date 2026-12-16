#!/usr/bin/env bash
# Test up.sh (kiểm đầu vào) và kubeconfig.sh trên cây thư mục tạm với ssh/network giả — không gọi GCP.
set -u
SRC=$(cd "$(dirname "$0")/.." && pwd)
fail=0
want() { if eval "$2"; then echo "OK   $1"; else echo "SAI  $1"; echo "$3" | sed 's/^/     /'; fail=1; fi; }
tree() { # tree <thư mục> — bản sao tối thiểu của cinema-infra
  mkdir -p "$1/gcp" "$1/charts/cinema-data" "$1/secrets/gcp-jwt" "$1/scripts"
  cp "$SRC/versions.env" "$1/"; cp "$SRC"/gcp/*.sh "$1/gcp/"
  cp "$SRC/charts/cinema-data/values-gcp.yaml" "$1/charts/cinema-data/"
  echo 'a=1' > "$1/secrets/gcp.env"; touch "$1/secrets/gcp-jwt/private.pem"
  printf '#!/usr/bin/env bash\necho "MẠNG ĐƯỢC GỌI"; exit 7\n' > "$1/gcp/network.sh"; chmod +x "$1/gcp/network.sh"
}

# I1: endpoint R2 đã điền thì up.sh đi tiếp, dù comment vẫn có chữ ACCOUNT_ID.
T=$(mktemp -d); tree "$T"
sed -i '' 's#https://ACCOUNT_ID\.#https://abc123.#' "$T/charts/cinema-data/values-gcp.yaml"
out=$(PROJECT=demo bash "$T/gcp/up.sh" 2>&1)
want "up.sh đi tiếp khi endpoint R2 đã điền" 'grep -q "MẠNG ĐƯỢC GỌI" <<< "$out"' "$out"
T2=$(mktemp -d); tree "$T2"
out=$(PROJECT=demo bash "$T2/gcp/up.sh" 2>&1)
want "up.sh dừng khi endpoint R2 còn ACCOUNT_ID" 'grep -q "chưa điền ACCOUNT_ID" <<< "$out" && ! grep -q "MẠNG ĐƯỢC GỌI" <<< "$out"' "$out"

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
exit $fail
