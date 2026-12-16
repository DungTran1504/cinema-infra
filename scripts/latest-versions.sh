#!/usr/bin/env bash
# In bản mới nhất của các thành phần để ghim vào versions.env (không ghi file).
set -euo pipefail
gh_latest() { curl -fsSL "https://api.github.com/repos/$1/releases/latest" | jq -r .tag_name; }
# Chỉ mục tìm kiếm của Maven Central hay chậm; đọc thẳng maven-metadata.xml.
maven_latest() { curl -fsSL "https://repo1.maven.org/maven2/${1//.//}/$2/maven-metadata.xml" | sed -n 's:.*<release>\(.*\)</release>.*:\1:p'; }
digest() { docker buildx imagetools inspect "$1" --format '{{json .Manifest}}' | jq -r '.digest'; }

k3s=$(gh_latest k3s-io/k3s)
echo "K3S_IMAGE=rancher/k3s:${k3s//+/-}"
echo "HELM_VERSION=$(gh_latest helm/helm)"
# Chart operator CNPG chính thức; appVersion in ra stderr để ghi VERSIONS.md.
idx=$(curl -fsSL https://cloudnative-pg.github.io/charts/index.yaml)
chart=$(awk '/^  cloudnative-pg:/{f=1;next} f&&/^  [a-z]/{f=0} f&&/^    version:/{print $2; exit}' <<< "$idx")
app=$(awk '/^  cloudnative-pg:/{f=1;next} f&&/^  [a-z]/{f=0} f&&/^    appVersion:/{print $2; exit}' <<< "$idx")
echo "CNPG_CHART_VERSION=$chart"
echo "(cloudnative-pg chart $chart = operator $app)" >&2
echo "CNPG_PG_IMAGE=ghcr.io/cloudnative-pg/postgresql:17@$(digest ghcr.io/cloudnative-pg/postgresql:17)"
echo "REDIS_IMAGE=redis:8-alpine@$(digest redis:8-alpine)"
echo "BUSYBOX_IMAGE=busybox:stable@$(digest busybox:stable)"
echo "K6_VERSION=$(gh_latest grafana/k6)"
echo "CHECKSTYLE_VERSION=$(maven_latest com.puppycrawl.tools checkstyle)"
echo "CHECKSTYLE_PLUGIN_VERSION=$(maven_latest org.apache.maven.plugins maven-checkstyle-plugin)"
echo "ACTIONS_CHECKOUT=$(gh_latest actions/checkout | cut -d. -f1)"
echo "ACTIONS_SETUP_JAVA=$(gh_latest actions/setup-java | cut -d. -f1)"

# Kế hoạch 5 (cụm GCP + giám sát).
chart_latest() { # <index-url> <tên chart>
  curl -fsSL "$1" | awk -v c="  $2:" '$0==c{f=1;next} f&&/^  [a-z]/{f=0} f&&/^    version:/{print $2; exit}'
}
echo "ALLOY_CHART_VERSION=$(chart_latest https://grafana.github.io/helm-charts/index.yaml alloy)"
echo "KSM_CHART_VERSION=$(chart_latest https://prometheus-community.github.io/helm-charts/index.yaml kube-state-metrics)"
cf=$(gh_latest cloudflare/cloudflared)
echo "CLOUDFLARED_IMAGE=cloudflare/cloudflared:$cf@$(digest "cloudflare/cloudflared:$cf")"
re=$(gh_latest oliver006/redis_exporter)
echo "REDIS_EXPORTER_IMAGE=oliver006/redis_exporter:$re@$(digest "oliver006/redis_exporter:$re")"
pr=$(gh_latest prometheus/prometheus)
echo "PROMETHEUS_IMAGE=prom/prometheus:$pr@$(digest "prom/prometheus:$pr")"
lo=$(gh_latest grafana/loki | sed 's/^v//')
echo "LOKI_IMAGE=grafana/loki:$lo@$(digest "grafana/loki:$lo")"
gr=$(gh_latest grafana/grafana | sed 's/^v//')
echo "GRAFANA_IMAGE=grafana/grafana:$gr@$(digest "grafana/grafana:$gr")"
k6v=$(gh_latest grafana/k6 | sed 's/^v//')
echo "K6_IMAGE=grafana/k6:$k6v@$(digest "grafana/k6:$k6v")"
rn=$(gh_latest actions/runner)
echo "GH_RUNNER_VERSION=$rn"
echo "GH_RUNNER_SHA256=$(curl -fsSL "https://api.github.com/repos/actions/runner/releases/tags/$rn" \
  | jq -r --arg n "actions-runner-linux-x64-${rn#v}.tar.gz" '.assets[] | select(.name == $n) | .digest | sub("^sha256:"; "")')"
