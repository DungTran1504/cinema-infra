# Phiên bản đã ghim

Tra ngày 08/12/2026 bằng `scripts/latest-versions.sh`. Giá trị máy đọc ở `versions.env`; sửa cả hai khi nâng bản. Image của chart còn ghi ở `charts/*/values.yaml` — `scripts/test-charts.sh` báo SAI nếu lệch `versions.env`.

| Thành phần | Phiên bản | Nguồn |
|---|---|---|
| k3s (image k3d) | `rancher/k3s:v1.37.3-k3s1` | github.com/k3s-io/k3s/releases |
| Helm | `v4.3.3` | github.com/helm/helm/releases |
| Chart operator CloudNativePG | `0.29.2` (operator `1.30.2`) | cloudnative-pg.github.io/charts |
| PostgreSQL (CNPG) | `ghcr.io/cloudnative-pg/postgresql:17@sha256:70664ebc…` | ghcr.io/cloudnative-pg/postgresql |
| Redis | `redis:8-alpine@sha256:87c61606…` | hub.docker.com/_/redis |
| BusyBox (pod thử NetworkPolicy) | `busybox:stable@sha256:73aaf090…` | hub.docker.com/_/busybox |
| k6 | `v2.4.0` | github.com/grafana/k6/releases |
| Checkstyle | `14.5.0` | repo1.maven.org (maven-metadata.xml) |
| maven-checkstyle-plugin | `3.6.0` | repo1.maven.org (maven-metadata.xml) |
| actions/checkout | `v7` | github.com/actions/checkout/releases |
| actions/setup-java | `v6` | github.com/actions/setup-java/releases |

## Kế hoạch 5 (cụm GCP + giám sát) — tra 08/12/2026

| Thành phần | Phiên bản | Nguồn |
|---|---|---|
| Chart Grafana Alloy | `1.16.0` | grafana.github.io/helm-charts |
| Chart kube-state-metrics | `9.1.1` | prometheus-community.github.io/helm-charts |
| cloudflared | `cloudflare/cloudflared:2026.12.0@sha256:cfe98613…` | github.com/cloudflare/cloudflared |
| redis_exporter | `oliver006/redis_exporter:v1.99.0@sha256:2c0cdc24…` | github.com/oliver006/redis_exporter |
| Prometheus | `prom/prometheus:v3.16.0@sha256:e0498764…` | github.com/prometheus/prometheus |
| Loki | `grafana/loki:3.7.11@sha256:4c86f2ad…` | github.com/grafana/loki |
| Grafana | `grafana/grafana:13.3.2@sha256:81556409…` | github.com/grafana/grafana |
| GitHub Actions runner (node-1, tra 16/12/2026) | `v2.339.0`, sha256 `f0838d46…` (linux-x64) | github.com/actions/runner/releases |
