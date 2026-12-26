"""Kiểm dashboard sinh từ gen.py: uid cố định, panel có truy vấn, không chồng ô, đủ 5 dashboard theo spec §14."""
import unittest

import gen


class DashboardTest(unittest.TestCase):

    def setUp(self):
        self.boards = gen.build()

    def test_five_dashboards_with_fixed_unique_uids(self):
        uids = [b["uid"] for b in self.boards]
        self.assertEqual(sorted(uids), sorted(["cinema-cluster", "cinema-services", "cinema-booking", "cinema-data", "cinema-realtime"]))

    def test_every_panel_has_query_and_title(self):
        for b in self.boards:
            for p in b["panels"]:
                self.assertTrue(p["title"].strip(), b["uid"])
                self.assertTrue(p["targets"] and p["targets"][0]["expr"].strip(), f'{b["uid"]}: {p["title"]}')
                self.assertEqual(p["datasource"]["uid"], "prom")

    def test_panels_do_not_overlap(self):
        for b in self.boards:
            cells = set()
            for p in b["panels"]:
                g = p["gridPos"]
                for x in range(g["x"], g["x"] + g["w"]):
                    for y in range(g["y"], g["y"] + g["h"]):
                        self.assertNotIn((x, y), cells, f'{b["uid"]}: {p["title"]} chồng ô')
                        cells.add((x, y))
                self.assertLessEqual(g["x"] + g["w"], 24)

    def test_booking_dashboard_watches_invariants_and_hpa(self):
        exprs = " ".join(t["expr"] for b in self.boards if b["uid"] == "cinema-booking" for p in b["panels"] for t in p["targets"])
        for metric in ["booking_double_sold_seats", "booking_paid_orders_missing_tickets", "booking_stuck_pending_orders", "booking_stuck_refunds",
                       "booking_holds_total", "booking_webhooks_total", "booking_holds_expired_seats_total",
                       "kube_horizontalpodautoscaler_status_current_replicas"]:
            self.assertIn(metric, exprs)

    def test_realtime_dashboard_has_delivery_latency(self):
        exprs = " ".join(t["expr"] for b in self.boards if b["uid"] == "cinema-realtime" for p in b["panels"] for t in p["targets"])
        self.assertIn("realtime_delivery_latency_seconds_bucket", exprs)


if __name__ == "__main__":
    unittest.main()
