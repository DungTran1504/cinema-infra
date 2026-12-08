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
exit $fail
