#!/usr/bin/env bash
# runner-install.sh <owner/cinema-be> — cài runner GitHub Actions (systemd) trên node-1, nhãn cinema-gcp.
# Token đăng ký lấy ở GitHub → repo → Settings → Actions → Runners → New self-hosted runner; nhập khi được hỏi (không lên dòng lệnh).
set -euo pipefail
source "$(dirname "$0")/config.sh"
repo=${1:?owner/cinema-be}
read -r -s -p "Token đăng ký runner: " token; echo
ver=$(curl -fsSL https://api.github.com/repos/actions/runner/releases/latest | jq -r .tag_name | sed 's/^v//')
remote="set -e; read -r t
mkdir -p ~/actions-runner && cd ~/actions-runner
[ -f config.sh ] || { curl -fsSL -o r.tgz https://github.com/actions/runner/releases/download/v$ver/actions-runner-linux-x64-$ver.tar.gz && tar xzf r.tgz && rm r.tgz; }
command -v helm >/dev/null || { curl -fsSL https://get.helm.sh/helm-$HELM_VERSION-linux-amd64.tar.gz | sudo tar xz -C /usr/local/bin --strip-components 1 linux-amd64/helm; }
mkdir -p ~/.kube && sudo cat /etc/rancher/k3s/k3s.yaml > ~/.kube/config && chmod 600 ~/.kube/config
./config.sh --unattended --replace --url https://github.com/$repo --token \"\$t\" --name cinema-node-1 --labels cinema-gcp
sudo ./svc.sh install && sudo ./svc.sh start"
if [ "${DRY_RUN:-}" = 1 ]; then echo "[dry-run] cinema-node-1: $remote"; else printf '%s\n' "$token" | "$ROOT/gcp/ssh.sh" cinema-node-1 "$remote"; fi
echo "runner cinema-gcp đã cài; bật deploy GCP: GitHub → Settings → Variables → DEPLOY_ENVS = [\"gcp\"]"
echo "Giai đoạn cụm chỉ để [\"gcp\"]: thêm \"k3d\" thì mỗi lần Mac tắt máy, job k3d nằm chờ runner tới 24 giờ."
