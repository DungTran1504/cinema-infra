#!/usr/bin/env bash
# Kiểm cấu hình giám sát không cần cụm: render chart Alloy, soi config.alloy, `alloy validate` (nếu có Docker).
set -uo pipefail
D=$(cd "$(dirname "$0")" && pwd)
source "$D/../versions.env"
fails=0
ok() { echo "OK   $1"; }
bad() { echo "SAI  $1"; fails=$((fails + 1)); }

chart="$HOME/Library/Caches/helm/repository/alloy-$ALLOY_CHART_VERSION.tgz"
[ -f "$chart" ] || chart="grafana/alloy --version $ALLOY_CHART_VERSION"
# shellcheck disable=SC2086
ds=$(helm template alloy $chart -f "$D/alloy-values.yaml" --set-file alloy.configMap.content="$D/config.alloy" 2>&1) || { bad "helm template alloy: $ds"; ds=""; }
n=$(grep -c -- '- name: HOSTNAME' <<< "$ds")
[ "$n" = 1 ] && ok "Alloy có đúng 1 biến HOSTNAME" || bad "Alloy có $n biến HOSTNAME (mong 1)"
grep -A3 -- '- name: HOSTNAME' <<< "$ds" | grep -q 'fieldPath: spec.nodeName' && ok "HOSTNAME = spec.nodeName" || bad "HOSTNAME không lấy từ spec.nodeName"

# Block <loại> "<tên>" { ... } của config.alloy (đếm ngoặc).
block() { awk -v h="$1 \"$2\" {" 'index($0,h)==1{on=1} on{print; d+=gsub(/{/,"{"); d-=gsub(/}/,"}"); if(d==0) exit}' "$D/config.alloy"; }
block discovery.relabel scrape | grep -B2 -A2 'kube-state-metrics' | grep -q 'action *= "drop"' \
  && ok "scrape chung bỏ kube-state-metrics" || bad "scrape chung vẫn đổi nhãn namespace/pod của kube-state-metrics"
ksm=$(block prometheus.scrape ksm)
grep -q 'honor_labels *= true' <<< "$ksm" && ok "scrape kube-state-metrics giữ nhãn gốc (honor_labels)" || bad "thiếu prometheus.scrape \"ksm\" với honor_labels = true"
grep -q 'kube-state-metrics' <<< "$(block discovery.relabel ksm)" && ok "discovery ksm chỉ giữ kube-state-metrics" || bad "thiếu discovery.relabel \"ksm\""

# Bản nhẹ cho E3 (LIGHT=1 install.sh): không thu log, scrape 60 s — để VM4 không thành nút cổ chai khi đo trần.
light=$(bash "$D/light-config.sh" 2>&1) || { bad "light-config.sh: $light"; light=""; }
[ -n "$light" ] && ! grep -q 'loki.source.kubernetes' <<< "$light" && ok "bản nhẹ không thu log" || bad "bản nhẹ trống hoặc vẫn thu log"
iv=$(grep -o 'scrape_interval *= *"[^"]*"' <<< "$light" | sort -u)
[ -n "$light" ] && [ "$iv" = 'scrape_interval = "60s"' ] && ok "bản nhẹ scrape 60s" || bad "bản nhẹ scrape: ${iv:-không có}"
grep -q 'LIGHT' "$D/install.sh" && grep -q 'light-config.sh' "$D/install.sh" && ok "install.sh dùng bản nhẹ khi LIGHT=1" || bad "install.sh chưa hỗ trợ LIGHT=1"

validate() { # validate <tên> <file>
  local out
  out=$(docker run --rm -e HOSTNAME=n1 -v "$2:/c/config.alloy:ro" "grafana/alloy:v${ALLOY_APP_VERSION:-1.22.0}" validate /c/config.alloy 2>&1) \
    && ok "alloy validate $1" || bad "alloy validate $1: $(tail -5 <<< "$out")"
}
if docker info >/dev/null 2>&1; then
  validate config.alloy "$D/config.alloy"
  if [ -n "$light" ]; then
    tmp=$(mktemp -d); printf '%s\n' "$light" > "$tmp/light.alloy"; validate "bản nhẹ" "$tmp/light.alloy"; rm -rf "$tmp"
  fi
else echo "BỎ QUA alloy validate (không có Docker)"; fi

[ $fails = 0 ] && echo "test-monitoring: tất cả OK" || { echo "test-monitoring: $fails SAI"; exit 1; }
