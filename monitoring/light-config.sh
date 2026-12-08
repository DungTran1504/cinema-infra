#!/usr/bin/env bash
# In bản nhẹ của config.alloy cho E3: bỏ phần log, scrape 60 s.
set -euo pipefail
D=$(cd "$(dirname "$0")" && pwd)
grep -q '^// --- Log pod' "$D/config.alloy" || { echo "không thấy mốc '// --- Log pod' trong config.alloy" >&2; exit 1; }
awk '/^\/\/ --- Log pod/{exit} {print}' "$D/config.alloy" | sed 's/scrape_interval = "15s"/scrape_interval = "60s"/'
