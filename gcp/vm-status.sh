#!/usr/bin/env bash
# vm-status.sh <vm> — in trạng thái VM (RUNNING, TERMINATED…) theo đúng project của config.sh.
set -euo pipefail
source "$(dirname "$0")/config.sh"
vm=${1:?vm}
gcloud compute instances describe "$vm" --zone "$(vm_field "$vm" 2)" --format='value(status)'
