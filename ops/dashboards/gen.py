"""Sinh 5 dashboard Grafana (spec §14) từ danh sách panel gọn. Chạy: python3 gen.py → ghi <uid>.json cạnh file này."""
import json
import os

DS = {"type": "prometheus", "uid": "prom"}


def q(expr, legend=""):
    return {"expr": expr, "legendFormat": legend}


def panel(title, targets, unit="short", kind="timeseries", thresholds=None):
    p = {"title": title, "type": kind, "datasource": DS, "targets": targets,
         "fieldConfig": {"defaults": {"unit": unit}, "overrides": []}, "options": {}}
    if thresholds is not None:
        p["fieldConfig"]["defaults"]["thresholds"] = {"mode": "absolute", "steps": thresholds}
        p["fieldConfig"]["defaults"]["color"] = {"mode": "thresholds"}
    return p


RED_IF_ABOVE_0 = [{"color": "green", "value": None}, {"color": "red", "value": 1}]

BOARDS = [
    ("cinema-cluster", "Cụm và nút", [
        panel("CPU theo nút (%)", [q('100 * (1 - avg by (node) (rate(node_cpu_seconds_total{mode="idle"}[1m])))', "{{node}}")], "percent"),
        panel("RAM đã dùng theo nút (%)", [q("100 * (1 - node_memory_MemAvailable_bytes / node_memory_MemTotal_bytes)", "{{node}}")], "percent"),
        panel("Mạng vào theo nút", [q('sum by (node) (rate(node_network_receive_bytes_total{device!~"lo|veth.*|cni.*|flannel.*"}[1m]))', "{{node}}")], "Bps"),
        panel("Mạng ra theo nút", [q('sum by (node) (rate(node_network_transmit_bytes_total{device!~"lo|veth.*|cni.*|flannel.*"}[1m]))', "{{node}}")], "Bps"),
        panel("CPU theo pod (namespace cinema)", [q('sum by (pod) (rate(container_cpu_usage_seconds_total{namespace="cinema",container!=""}[1m]))', "{{pod}}")], "cores"),
        panel("Pod khởi động lại trong 1 giờ", [q("sum by (namespace, pod) (increase(kube_pod_container_status_restarts_total[1h])) > 0", "{{namespace}}/{{pod}}")]),
        panel("Nút Ready", [q('sum(kube_node_status_condition{condition="Ready",status="true"})')], kind="stat"),
    ]),
    ("cinema-services", "Từng service", [
        panel("Request/giây", [q('sum by (app) (rate(http_server_requests_seconds_count{namespace="cinema"}[1m]))', "{{app}}")], "reqps"),
        panel("Tỉ lệ lỗi 5xx (%)", [q('100 * sum by (app) (rate(http_server_requests_seconds_count{namespace="cinema",status=~"5.."}[1m])) / sum by (app) (rate(http_server_requests_seconds_count{namespace="cinema"}[1m]))', "{{app}}")], "percent"),
        panel("Độ trễ p50", [q('histogram_quantile(0.5, sum by (app, le) (rate(http_server_requests_seconds_bucket{namespace="cinema"}[1m])))', "{{app}}")], "s"),
        panel("Độ trễ p95", [q('histogram_quantile(0.95, sum by (app, le) (rate(http_server_requests_seconds_bucket{namespace="cinema"}[1m])))', "{{app}}")], "s"),
        panel("Độ trễ p99", [q('histogram_quantile(0.99, sum by (app, le) (rate(http_server_requests_seconds_bucket{namespace="cinema"}[1m])))', "{{app}}")], "s"),
        panel("Heap JVM theo pod", [q('sum by (pod) (jvm_memory_used_bytes{area="heap",namespace="cinema"})', "{{pod}}")], "bytes"),
    ]),
    ("cinema-booking", "Nghiệp vụ đặt vé", [
        panel("Lượt giữ ghế/giây theo kết quả", [q("sum by (result) (rate(booking_holds_total[1m]))", "{{result}}")], "ops"),
        panel("Đơn/giây theo trạng thái", [q("sum by (status) (rate(booking_orders_total[1m]))", "{{status}}")], "ops"),
        panel("Webhook/giây theo kết quả (trùng, sai chữ ký, cũ…)", [q("sum by (result) (rate(booking_webhooks_total[1m]))", "{{result}}")], "ops"),
        panel("Ghế job nhả/phút", [q("60 * sum(rate(booking_holds_expired_seats_total[5m]))")]),
        panel("Ghế bán trùng (phải = 0)", [q("max(booking_double_sold_seats)")], kind="stat", thresholds=RED_IF_ABOVE_0),
        panel("Đơn PAID thiếu vé (phải = 0)", [q("max(booking_paid_orders_missing_tickets)")], kind="stat", thresholds=RED_IF_ABOVE_0),
        panel("Đơn treo quá hạn (phải = 0)", [q("max(booking_stuck_pending_orders)")], kind="stat", thresholds=RED_IF_ABOVE_0),
        panel("Đơn chờ hoàn tiền quá 10 phút (phải = 0)", [q("max(booking_stuck_refunds)")], kind="stat", thresholds=RED_IF_ABOVE_0),
        panel("Số bản HPA", [q('kube_horizontalpodautoscaler_status_current_replicas{namespace="cinema"}', "{{horizontalpodautoscaler}}")]),
        panel("Phát delta lỗi / bị bỏ", [q("sum(rate(booking_publish_failures_total[1m]))", "lỗi"), q("sum(rate(booking_publish_dropped_total[1m]))", "bỏ")], "ops"),
    ]),
    ("cinema-data", "PostgreSQL và Redis", [
        panel("Postgres: độ trễ sao chép", [q('max by (pod) (cnpg_pg_replication_lag{namespace="cinema"})', "{{pod}}")], "s"),
        panel("Postgres: bản chính (1 = chính)", [q('1 - cnpg_pg_replication_in_recovery{namespace="cinema"}', "{{pod}}")]),
        panel("Postgres: kết nối", [q('sum by (pod) (cnpg_backends_total{namespace="cinema"})', "{{pod}}")]),
        panel("Postgres: WAL lưu trữ lỗi", [q('sum by (pod) (increase(cnpg_pg_stat_archiver_failed_count{namespace="cinema"}[1h]))', "{{pod}}")]),
        panel("Redis: master (1 = master)", [q('redis_instance_info{namespace="cinema",role="master"}', "{{pod}}")]),
        panel("Redis: kết nối client", [q('redis_connected_clients{namespace="cinema"}', "{{pod}}")]),
    ]),
    ("cinema-realtime", "Realtime", [
        panel("Kết nối WebSocket", [q("sum by (pod) (realtime_connections)", "{{pod}}")]),
        panel("Tin gửi/giây", [q("sum(rate(realtime_messages_sent_total[1m]))")], "ops"),
        panel("Độ trễ commit → gửi client", [
            q("histogram_quantile(0.5, sum by (le) (rate(realtime_delivery_latency_seconds_bucket[1m])))", "p50"),
            q("histogram_quantile(0.95, sum by (le) (rate(realtime_delivery_latency_seconds_bucket[1m])))", "p95"),
            q("histogram_quantile(0.99, sum by (le) (rate(realtime_delivery_latency_seconds_bucket[1m])))", "p99")], "s"),
        panel("Thời gian phát tới các phiên (trung bình)", [q("sum(rate(realtime_fanout_seconds_sum[1m])) / sum(rate(realtime_fanout_seconds_count[1m]))")], "s"),
        panel("Lệch đồng hồ giữa máy (lần/phút)", [q("60 * sum(rate(realtime_delivery_clock_skew_total[5m]))")]),
    ]),
]


def layout(panels):
    out = []
    for i, p in enumerate(panels):
        p = dict(p, id=i + 1, gridPos={"x": (i % 2) * 12, "y": (i // 2) * 8, "w": 12, "h": 8})
        out.append(p)
    return out


def build():
    return [{"uid": uid, "title": f"Cinema — {title}", "tags": ["cinema"], "timezone": "Asia/Ho_Chi_Minh", "refresh": "10s",
             "time": {"from": "now-30m", "to": "now"}, "schemaVersion": 39, "panels": layout(panels)}
            for uid, title, panels in BOARDS]


if __name__ == "__main__":
    here = os.path.dirname(os.path.abspath(__file__))
    for b in build():
        with open(os.path.join(here, f'{b["uid"]}.json'), "w", encoding="utf-8") as f:
            json.dump(b, f, ensure_ascii=False, indent=2)
        print(f'đã ghi {b["uid"]}.json ({len(b["panels"])} panel)')
