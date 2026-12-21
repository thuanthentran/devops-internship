# Bảng thành phần

| | kubelet | cAdvisor | API server | CoreDNS |
| --- | --- | --- | --- | --- |
| dạng chạy | tiến trình | thư viện nằm trong tiến trình kubelet | static pod | deployment |
| cổng | 10250 | 10250 | 6443 | 9153 |
| giao thức | https | https | https | http |
| endpoint | /metrics | /metrics/cadvisor | /metrics | /metrics |

# So sánh exporter và thành phần tự mở /metrics

Exporter là một chương trình chạy riêng, cạnh nguồn cần đo. Nguồn đó không nói được định dạng Prometheus (kernel chỉ có file `/proc`, API server chỉ trả JSON về object), nên exporter tự đọc rồi phiên dịch sang metric và mở `/metrics` cho Prometheus scrape.

Các thành phần như kubelet, API server, CoreDNS không cần exporter vì code của chúng đã tích hợp sẵn thư viện Prometheus, tự mở `/metrics`.

cAdvisor thuộc loại thứ ba: không phải exporter riêng, cũng không phải thành phần độc lập, mà là một thư viện tích hợp sẵn trong kubelet, chỉ mở thêm đường dẫn `/metrics/cadvisor` trên cùng cổng 10250.

# Hai exporter thật của chart

- node-exporter: đo tài nguyên vật lý của node (CPU, RAM, disk, mạng), DaemonSet mỗi node một Pod.
- kube-state-metrics: đo trạng thái khai báo trong API server (Pod, Deployment...), một Deployment.

# Số liệu bằng chứng (16/12)

CPU thật 0,32 core / request 3,2 core / allocatable 4 core, nên `KubeCPUOvercommit` bắn do request quá lớn so với allocatable chứ không phải do dùng nhiều.

| Truy vấn | Kết quả | Nguồn |
| --- | --- | --- |
| `count by (job) (up)` | 20 target (kubelet 6, node-exporter 2, coredns 2, ...) | Prometheus tự sinh `up` cho mỗi target |
| `node_memory_MemAvailable_bytes` | `.54` ~1,82GB, `.122` ~3,47GB | node-exporter; `instance` là IP Node vì `hostNetwork` |
| `count(kube_pod_info)` | 73 Pod | kube-state-metrics |

# So sánh ba cách khai báo target (Grafana, 16/12)

Cùng một đích (Pod Grafana), ba cách chỉ khác nhau ở **cách ghi địa chỉ**:

| Nhãn trên series `up` | ServiceMonitor | PodMonitor | Static (ScrapeConfig) |
| --- | --- | --- | --- |
| `job` | `kps-grafana` (tên Service) | `monitoring/grafana` (namespace/tên PodMonitor) | `grafana-static` (tự viết) |
| `instance` | `10.42.0.208:3000` (Pod IP) | `10.42.0.208:3000` (Pod IP) | `kps-grafana.monitoring.svc.cluster.local:80` (DNS Service) |
| `pod` | có | có | không |
| `container` | có | có | không |
| `namespace` | có | có | không |
| `service` | có | không | không |
| `endpoint` | `http-web` (tên port của Service) | `grafana` (tên port của container) | không |

Ghi chú:

- Static chỉ có `instance` và `job` vì Prometheus không dò gì, chỉ biết chuỗi đã viết. Muốn có `namespace`, `pod`... phải tự thêm vào `labels:`.
- Static đi qua Service nên Prometheus không biết đang scrape Pod nào; Service nhiều Pod thì mỗi lần trúng một Pod ngẫu nhiên.
- Scale Grafana lên 2 Pod: ServiceMonitor 2 target, PodMonitor 2 target, static vẫn 1.

# Khi nào dùng cái nào 
- Ưu tiên 1: ServiceMonitor. Điều kiện: target có Service và Service đó expose cổng metrics. Vì sao đứng đầu: tự dò, tự cập nhật khi Pod đổi, có đủ nhãn namespace, pod, service.
- Ưu tiên 2: PodMonitor. Điều kiện: Pod có cổng metrics nhưng Service không expose, hoặc không có Service (ví dụ Traefik). Vẫn tự dò và đủ nhãn Pod.
- Ưu tiên 3: ScrapeConfig / additionalScrapeConfigs (static). Điều kiện: không có Pod hay Service nào trong cụm để dò, ví dụ máy ngoài cụm, hộp vật lý, endpoint công khai. Nhược điểm: địa chỉ ghi tay, thiếu nhãn, không tự cập nhật.

# E. ServiceMonitor khai báo trong values.yaml

Service mới có `/metrics` thì đi kèm một ServiceMonitor, viết trong `prometheus.additionalServiceMonitors` của `values.yaml` (Velero, `music-exporter`). Ba điều kiện để có target:

- Nhãn `release: kps` (`additionalLabels`): Prometheus CR chỉ nhận object có nhãn này. Thiếu thì không báo lỗi, chỉ là không có target.
- `namespaceSelector` đúng namespace của Service, `selector.matchLabels` khớp nhãn Service.
- `port` ghi **tên** cổng của Service, không phải số. Chart `k8s/app` vì vậy có thêm `service.portName`.

# F. Grafana: tài khoản và TLS

- Tài khoản: Vault `secret/monitoring/grafana-admin` → ExternalSecret → Secret `grafana-admin` → `grafana.admin.existingSecret`. Mật khẩu không nằm trong Git.
- TLS: Gateway riêng ở ns `monitoring` (Gateway chỉ đọc Secret `grafana-tls` cùng namespace, `allowedRoutes` giới hạn route) + HTTPRoute tới `kps-grafana:80`. Chọn Gateway API thay `grafana.ingress` vì cụm dùng Traefik với Gateway API. Cert tự ký nên phải `curl --resolve`/`-k`.

# G. Dashboard

Dựng tay trên Grafana từ PromQL, export JSON ("export for sharing externally" để lại `${DS_PROMETHEUS}` mà sidecar không thay, nên phải sửa), rồi đưa vào ConfigMap. Sidecar nạp ConfigMap có nhãn `grafana_dashboard: "1"` (nhãn nằm dưới `metadata`, không dưới `data`). Có hai dashboard: Velero, Blackbox. Thiếu nhãn thì dashboard không hiện mà không báo lỗi.

# H. Blackbox exporter

Exporter đứng **bên ngoài** thăm endpoint như người dùng thật. Prometheus gọi `/probe?target=...&module=http_2xx`, blackbox đi thăm target rồi trả `probe_success`, `probe_duration_seconds`, `probe_ssl_earliest_cert_expiry`, `probe_http_status_code`. Target khai báo bằng CR **Probe** (không dùng ServiceMonitor). `insecure_skip_verify` vì cert tự ký, nên `probe_success = 1` chỉ chứng minh bắt tay TLS được, không chứng minh cert hợp lệ. Rule: `ProbeFailed`, `CertExpiringSoon`, `ProbeSlow`. Đã thử `scale web=0` → Slack nhận `[FIRING] ProbeFailed`.

# I. Custom exporter

Tự viết bằng Python (`apps/exporter`, `prometheus_client`, collector tuỳ biến chạy truy vấn đúng lúc scrape). Đo biến động của Postgres: `music_table_rows` (Gauge), `music_table_{inserts,updates,deletes}_total` (Counter từ `pg_stat_user_tables`), `music_exporter_up`. Role `music_exporter` chỉ `SELECT` (riêng `users` chỉ cột `id`). Chạy như một service bình thường (Deployment `exporter` ns `music`, chart `k8s/app`, NetworkPolicy chỉ cho Prometheus vào cổng 8000), ServiceMonitor trong `values.yaml`, 4 rule trong `rule-business.yaml`. Đã thử INSERT rồi DELETE một dòng `genres` → Slack `[FIRING] MusicRowsDeleted`. Counter của Postgres về 0 khi khởi động lại, nên rule dùng `increase()`.

# Luồng tổng thể

- **Khai báo:** ServiceMonitor / PodMonitor / Probe / PrometheusRule / Prometheus (có `release: kps`) → Operator → sinh StatefulSet, Secret (cấu hình scrape), ConfigMap (rule) → Pod Prometheus.
- **Thu thập:** Pod Prometheus **scrape** `/metrics` của app/exporter theo target mà ServiceMonitor chọn bằng nhãn.
- **Cảnh báo:** Pod Prometheus so metric đã lưu với rule (đọc từ ConfigMap); thoả điều kiện thì gửi Alertmanager; Alertmanager route theo `severity` (`critical|warning`) → Slack.
- **Hiển thị:** Grafana **query** PromQL qua Service `kps-prometheus:9090` (không đi qua Operator), Service trả dữ liệu từ Pod. Grafana không lưu metric.

# Blackbox và custom exporter: bổ sung nhau

| Kịch bản | Alert bắn |
| --- | --- |
| `web` scale về 0 / DDoS làm app chậm hoặc sập | Blackbox (`ProbeFailed`/`ProbeSlow`); exporter im lặng vì DB không đổi |
| Ai đó xoá bài hát | Custom exporter (`MusicRowsDeleted`/`MusicRowsShrunk`); blackbox im lặng vì web vẫn trả 200 |
| Postgres sập | Cả hai: `ProbeFailed` cho `node.../health` (có `SELECT 1`, for 2m) rồi `MusicExporterDown` (for 3m); `app.` vẫn 200 vì là trang tĩnh |
| Pod `OOMKilled` liên tục | Alert của kube-state-metrics (như `KubePodCrashLooping`), không phải hai loại trên |

Blackbox canh "dịch vụ còn trả lời", custom exporter canh "dữ liệu còn đúng". DDoS chỉ đọc nên không làm DB đổi; SQL injection mới ghi được, nhưng 3 role `music_java|rust|python` chỉ `SELECT`.
