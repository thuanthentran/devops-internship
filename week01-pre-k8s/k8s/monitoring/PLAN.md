# Kế hoạch 4 ngày: kube-prometheus-stack (mentor giao 14/12)

Cập nhật lần cuối: 2026-12-16. Ký hiệu: `[x]` xong, `[~]` đang làm hoặc còn dở, `[ ]` chưa làm.

Mỗi checkpoint cần đủ ba thứ: **câu hỏi tự trả lời** (bằng lời mình), **thao tác trên cụm**, **bằng chứng** (lệnh hoặc ảnh). Ghi chú ghi vào `NOTE.md`, cuối ngày chép tóm tắt sang `reports/`.

## Tiến độ tổng

| | Checkpoint | Ngày dự kiến | Trạng thái | Ghi chú / file |
|---|---|---|---|---|
| A | CRD trong chart | 14/12 | `[x]` | `day1-crd.md` |
| B | Lab v77 rồi `upgrade --install` v95 | 14/12 | `[x]` xong 15/12 | mốc ở `~/backups/kps-before`, `~/backups/kps-v77` |
| C | Exporter mặc định: là gì, ở đâu, chạy thế nào | 15/12 | `[x]` xong 16/12 | `day2-exporters.md`, `NOTE.md` |
| D | Static config, PodMonitor, ServiceMonitor | 15/12 | `[x]` xong 16/12 | `NOTE.md`, `podmonitor-grafana.yaml`, `staticconfig-grafana.yaml` |
| E | Service mới kèm ServiceMonitor trong `values.yaml` | 15/12 | `[ ]` | |
| F | Grafana: user/password, ingress TLS | 16/12 | `[ ]` | |
| G | Tạo dashboard trên Grafana | 16/12 | `[ ]` | |
| H | Blackbox exporter, xem trên Grafana | 17/12 | `[ ]` | |
| I | Custom exporter: định nghĩa và cách dùng | 17/12 | `[ ]` | |
| J | Tổng kết `NOTES.md`, report | 17/12 | `[ ]` | |

Thực tế đang chậm hơn dự kiến khoảng một ngày (lab B xong 15/12 thay vì 14/12, C xong 16/12 thay vì 15/12). Bước kế: E.

## Chi tiết từng checkpoint

### A. CRD `[x]`
- [x] 10 CRD là gì, tác dụng theo 3 nhóm (chạy cái gì, scrape cái gì, cảnh báo)
- [x] CR do chart tạo (41 CR), đọc một manifest CRD, schema và `kubectl explain`
- [x] Luồng CR → Operator → StatefulSet, Secret cấu hình, ConfigMap rule → Pod
- [x] Bẫy: Helm không cập nhật CRD khi `upgrade`
- [ ] Còn dở (tuỳ chọn): xem `ownerReferences` của StatefulSet; liệt kê `job_name` trong Secret cấu hình Prometheus; thử `--dry-run=server` với CR viết sai

### B. Lab nâng cấp `[x]`
- [x] Lưu trạng thái 94.5.0, gỡ release, 10 CRD, PVC
- [x] Cài v77.14.0, apply lại CR của mình (19 target `up`)
- [x] Chụp mốc v77, apply CRD 95.0.0 server-side, `helm upgrade --install` 95.0.0 (20/20 target)
- [x] Phát hiện: v77 thiếu nhãn `release: kps` ở ServiceMonitor Grafana
- [x] Học Helm: repo, search, show, template, install/upgrade/rollback/uninstall; apply client vs server-side, dry-run client vs server

### C. Exporter mặc định `[x]`
- [x] Việc 1: chart đóng gói exporter nào (subchart, `condition`)
- [x] Việc 2: node-exporter (DaemonSet, `hostNetwork`, mount host, cờ lọc filesystem, kernel namespace)
- [x] Việc 3: kube-state-metrics (trạng thái khai báo, `KubeCPUOvercommit` so request với allocatable)
- [x] Việc 4: kubelet, cAdvisor, API server, CoreDNS (đã hiểu chạy ở đâu, cổng nào, 3 đường dẫn kubelet)
  - [x] Hai Service: `kps-kubelet` do prometheus-operator tạo, `kps-coredns` do Helm tạo (nhãn `managed-by`)
  - [-] Bỏ qua (tuỳ chọn): xoá `kps-kubelet` thì bao lâu hồi phục, target có mất không (bạn tự chạy nếu muốn thử)
- [x] Việc 5: truy vấn bằng chứng (`rate(container_cpu...)`, `coredns_dns_requests_total`, `count by (job) (up)` = 20, `node_memory_MemAvailable_bytes`, `count(kube_pod_info)` = 73)
- [x] Bảng thành phần (dạng chạy, cổng, giao thức, endpoint) trong `NOTE.md`
- [x] Câu tự tóm: exporter khác thành phần tự mở `/metrics` ở điểm nào, cAdvisor thuộc loại nào

### D. Static config, PodMonitor, ServiceMonitor `[x]` xong 16/12 (còn dọn)
- [x] Cùng một target (Grafana) cấu hình bằng cả ba cách, so nhãn series `up`: bảng ở `NOTE.md` (file `podmonitor-grafana.yaml`, `staticconfig-grafana.yaml`)
- [x] Static (ScrapeConfig CR, khỏi `helm upgrade`; còn có `additionalScrapeConfigs` trong values): khi nào dùng, hạn chế (thiếu nhãn, qua Service nên không biết Pod)
- [x] PodMonitor khi không có Service (Traefik: Endpoints chỉ có 8000/8443), ServiceMonitor khi có Service; thứ tự ưu tiên ghi ở `NOTE.md`
- [x] Nhãn `job` mặc định: ServiceMonitor = tên Service, PodMonitor = `namespace/tên`, static = tự viết
- [ ] Thử `--dry-run=server` với CR sai để thấy schema từ chối (`sed 's/interval:/intervals:/' podmonitor-grafana.yaml | kubectl apply --dry-run=server -f -`)
- [x] Dọn: đã xoá PodMonitor `grafana` và ScrapeConfig `grafana` khỏi cụm (giữ file YAML để đọc lại)

### E. Service mới kèm ServiceMonitor trong `values.yaml` `[ ]`
- [ ] Khai báo bằng `prometheus.additionalServiceMonitors`
- [ ] Bẫy: nhãn `release: kps`, `namespaceSelector`, tên port (không phải số)
- [ ] Có thể kết hợp các rule CPU/RAM/disk 85%/PVC 85% mentor giao ngày 10/12

### F. Grafana: tài khoản và TLS `[ ]`
- [ ] User/password qua `grafana.admin.existingSecret` (đưa qua Vault và ESO như Slack)
- [ ] TLS: `grafana.ingress` hoặc HTTPRoute (cụm dùng Gateway API + Traefik, chứng chỉ tự ký)

### G. Dashboard `[ ]`
- [ ] Dựng tay từ PromQL, có biến `$namespace`
- [ ] Đưa vào Git bằng ConfigMap nhãn `grafana_dashboard: "1"` (sidecar tự nạp)

### H. Blackbox exporter `[ ]`
- [ ] Cài chart `prometheus-blackbox-exporter`, CR `Probe` kiểm HTTP/TLS `app.` và `node.`
- [ ] `probe_success`, `probe_ssl_earliest_cert_expiry`, dashboard, rule khi `probe_success == 0`

### I. Custom exporter `[ ]`
- [ ] Python `prometheus_client` đếm dòng `users`, `songs`, `playlists` từ Postgres (user chỉ `SELECT`)
- [ ] NetworkPolicy exporter → Postgres, Trivy quét image, ServiceMonitor
- [ ] Dùng làm alert business

### J. Tổng kết `[ ]`
- [ ] Hoàn thiện `NOTE.md`, report cuối
- [ ] Tự giải thích lại luồng exporter → Prometheus → Alertmanager/Grafana

## Việc đã tạm gác (không thuộc 4 ngày)
- 4 rule giả lập (CPU, RAM node, disk 85%, PVC 85%), route riêng cho `PodDeleted` (`group_by` có `uid`)
- Database HA (CloudNativePG, MongoDB), so sánh Loki và ELK
- Hai alert `KubeCPUOvercommit`, `KubeMemoryOvercommit` đang bật do cụm 2 node nhỏ

## Việc nhắc
- File chưa commit: `day2-exporters.md`, `PLAN.md`, `NOTE.md`, report 15/12
- Vault bị sealed sau mỗi lần khởi động lại máy (unseal bằng key của bạn)
- Dừng `rke2-server` và `deliver-instance` khi không dùng
