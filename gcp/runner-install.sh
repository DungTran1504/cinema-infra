#!/usr/bin/env bash
# runner-install.sh <owner/repo> — cài runner GitHub Actions (systemd) trên node-1, nhãn cinema-gcp.
# Tài khoản cá nhân không có runner chung nhiều repo: mỗi repo một runner, một thư mục.
# Token đăng ký lấy ở GitHub → repo → Settings → Actions → Runners → New self-hosted runner; nhập khi được hỏi (không lên dòng lệnh).
set -euo pipefail
source "$(dirname "$0")/config.sh"
repo=${1:?owner/repo}
re='^[A-Za-z0-9][A-Za-z0-9-]*/[A-Za-z0-9._-]+$'
name=${repo#*/}
[[ $repo =~ $re && $name != . && $name != .. ]] || { echo "repo không hợp lệ (cần <owner>/<repo>): $repo"; exit 2; }
# cinema-be giữ thư mục đã ghi trong sổ tay.
dir=actions-runner; [ "$name" = cinema-be ] || dir=actions-runner-$name
read -r -s -p "Token đăng ký runner (bỏ trống nếu runner đã cấu hình): " token; echo
ver=${GH_RUNNER_VERSION#v}
# Chạy lại được: config.sh và svc.sh install đều lỗi nếu đã làm ⇒ bỏ qua bước đã xong.
remote="set -e; read -r t || true
mkdir -p ~/$dir && cd ~/$dir
if [ ! -f config.sh ]; then
  curl -fsSL -o r.tgz https://github.com/actions/runner/releases/download/v$ver/actions-runner-linux-x64-$ver.tar.gz
  echo '$GH_RUNNER_SHA256  r.tgz' | sha256sum -c -
  tar xzf r.tgz
  rm r.tgz
fi
command -v helm >/dev/null || { curl -fsSL https://get.helm.sh/helm-$HELM_VERSION-linux-amd64.tar.gz | sudo tar xz -C /usr/local/bin --strip-components 1 linux-amd64/helm; }
mkdir -p ~/.kube && sudo cat /etc/rancher/k3s/k3s.yaml > ~/.kube/config && chmod 600 ~/.kube/config
if [ -f .runner ]; then echo 'runner đã cấu hình, giữ nguyên'
else
  [ -n \"\$t\" ] || { echo 'thiếu token đăng ký runner'; exit 1; }
  ./config.sh --unattended --replace --url https://github.com/$repo --token \"\$t\" --name cinema-node-1 --labels cinema-gcp
fi
[ -f .service ] || sudo ./svc.sh install
sudo ./svc.sh start"
if [ "${DRY_RUN:-}" = 1 ]; then echo "[dry-run] cinema-node-1: $remote"; else printf '%s\n' "$token" | "$ROOT/gcp/ssh.sh" cinema-node-1 "$remote"; fi
echo "runner cinema-gcp đã cài cho $repo; deploy: GitHub → $repo → Actions → deploy → Run workflow (env gcp)"
