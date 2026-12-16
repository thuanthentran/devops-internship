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