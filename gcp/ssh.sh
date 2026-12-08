#!/usr/bin/env bash
# ssh.sh <vm> [lệnh…] — SSH qua IAP (không cần IP công khai mở cổng).
set -euo pipefail
source "$(dirname "$0")/config.sh"
vm=${1:?vm}; shift
zone=$(vm_field "$vm" 2)
run gcloud compute ssh "$vm" --zone "$zone" --tunnel-through-iap ${1:+--command "$*"}
