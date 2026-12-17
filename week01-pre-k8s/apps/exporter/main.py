"""Custom exporter: đọc Postgres, phơi số liệu "biến động" của DB cho Prometheus.

Mỗi lần Prometheus scrape /metrics, collector chạy truy vấn đúng lúc đó
(không có vòng lặp nền, số liệu luôn tươi). /health không đụng DB.
"""
import os
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

import psycopg
from prometheus_client import CONTENT_TYPE_LATEST, REGISTRY, generate_latest
from prometheus_client.core import CounterMetricFamily, GaugeMetricFamily

DSN = (
    f"host={os.getenv('POSTGRES_HOST', 'postgres')} "
    f"dbname={os.environ['POSTGRES_DB']} "
    f"user={os.environ['POSTGRES_USER']} "
    f"password={os.environ['POSTGRES_PASSWORD']} "
    "connect_timeout=5"
)
PORT = int(os.getenv("PORT", "8000"))

# Danh sách cố định: tên bảng không bao giờ đến từ input, nên ghép vào SQL an toàn.
TABLES = ["artists", "genres", "songs", "playlists", "playlist_songs", "users"]
COUNT_SQL = " UNION ALL ".join(
    f"SELECT '{t}' AS tbl, COUNT(*) AS n FROM {t}" for t in TABLES
)
# Bộ đếm cộng dồn của chính Postgres (pg_stat_user_tables): ai cũng đọc được.
CHANGES_SQL = """
SELECT relname, n_tup_ins, n_tup_upd, n_tup_del
FROM pg_stat_user_tables
WHERE relname = ANY(%s)
"""


class MusicCollector:
    def collect(self):
        rows = GaugeMetricFamily(
            "music_table_rows", "Số dòng hiện có của bảng", labels=["table"]
        )
        ins = CounterMetricFamily(
            "music_table_inserts", "Số dòng đã INSERT (cộng dồn)", labels=["table"]
        )
        upd = CounterMetricFamily(
            "music_table_updates", "Số dòng đã UPDATE (cộng dồn)", labels=["table"]
        )
        dele = CounterMetricFamily(
            "music_table_deletes", "Số dòng đã DELETE (cộng dồn)", labels=["table"]
        )
        up = GaugeMetricFamily(
            "music_exporter_up", "1 nếu truy vấn DB thành công, 0 nếu lỗi"
        )
        try:
            with psycopg.connect(DSN) as conn, conn.cursor() as cur:
                cur.execute(COUNT_SQL)
                for tbl, n in cur.fetchall():
                    rows.add_metric([tbl], n)
                cur.execute(CHANGES_SQL, (TABLES,))
                for tbl, i, u, d in cur.fetchall():
                    ins.add_metric([tbl], i)
                    upd.add_metric([tbl], u)
                    dele.add_metric([tbl], d)
            up.add_metric([], 1)
        except Exception as exc:  # noqa: BLE001 - lỗi DB không được làm sập exporter
            print(f"scrape failed: {exc}", flush=True)
            up.add_metric([], 0)
        yield from (rows, ins, upd, dele, up)


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path == "/metrics":
            body, ctype, code = generate_latest(REGISTRY), CONTENT_TYPE_LATEST, 200
        elif self.path == "/health":
            body, ctype, code = b"ok", "text/plain", 200
        else:
            body, ctype, code = b"not found", "text/plain", 404
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *args):  # tắt access log: Prometheus scrape mỗi 30s rất ồn
        pass


if __name__ == "__main__":
    # Bỏ collector mặc định (python_gc, process_*) để /metrics chỉ có số liệu nghiệp vụ.
    for c in list(REGISTRY._collector_to_names):
        REGISTRY.unregister(c)
    REGISTRY.register(MusicCollector())
    ThreadingHTTPServer(("0.0.0.0", PORT), Handler).serve_forever()
