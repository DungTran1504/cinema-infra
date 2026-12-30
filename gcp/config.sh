# Cấu hình chung cho script GCP (source, không chạy trực tiếp).
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
source "$ROOT/versions.env"
PROJECT=${PROJECT:-$(gcloud config get project 2>/dev/null)}
# Mọi lệnh gcloud chạy đúng project hiển thị trong câu hỏi xác nhận, không theo project đang active.
export CLOUDSDK_CORE_PROJECT="$PROJECT"
REGION=asia-southeast1
NETWORK=cinema-vpc
SUBNET=cinema-subnet
SUBNET_RANGE=10.10.0.0/24
IAP_RANGE=35.235.240.0/20
# Tên kho là duy nhất toàn cầu nên lấy theo mã project (không ghi vào repo công khai).
BACKUP_BUCKET=${BACKUP_BUCKET:-$PROJECT-cinema-pg-backup}
NODE_SA=cinema-node@$PROJECT.iam.gserviceaccount.com
IMAGE_PROJECT=ubuntu-os-cloud
IMAGE_FAMILY=ubuntu-2404-lts-amd64
# tên|zone|ip|loại máy|đĩa GB|tag. Khu a hết đĩa SSD (30/12) nên node-1 ở chung khu b với node-2: mất khu b là mất cụm.
VMS=(
  "cinema-node-1|asia-southeast1-b|10.10.0.11|e2-standard-2|50|cinema-node"
  "cinema-node-2|asia-southeast1-b|10.10.0.12|e2-standard-2|50|cinema-node"
  "cinema-node-3|asia-southeast1-c|10.10.0.13|e2-standard-2|50|cinema-node"
  "cinema-ops|asia-southeast1-c|10.10.0.20|e2-medium|30|cinema-ops"
)
K3S_VERSION=$(printf '%s' "${K3S_IMAGE#rancher/k3s:}" | sed 's/-k3s/+k3s/')
export KUBE_CONTEXT=${KUBE_CONTEXT:-cinema-gcp}

vm_field() { # vm_field <tên> <chỉ số 1..6>
  local v; for v in "${VMS[@]}"; do [ "${v%%|*}" = "$1" ] && { echo "$v" | cut -d'|' -f"$2"; return; }; done
  echo "không có VM $1" >&2; return 1
}
# DRY_RUN=1 ⇒ chỉ in lệnh sẽ chạy.
run() { if [ "${DRY_RUN:-}" = 1 ]; then printf '[dry-run]'; printf ' %q' "$@"; echo; else "$@"; fi; }
confirm() {
  [ "${YES:-}" = 1 ] || [ "${DRY_RUN:-}" = 1 ] && return 0
  read -r -p "$1 — tiếp tục? [y/N] " a; [ "$a" = y ] || [ "$a" = Y ] || { echo "dừng"; exit 1; }
}
exists() { [ "${DRY_RUN:-}" != 1 ] && "$@" >/dev/null 2>&1; }
