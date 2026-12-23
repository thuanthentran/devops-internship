# Kế hoạch học Logging từ đầu (bắt đầu 21/12)

Cập nhật lần cuối: 2026-12-23. Ký hiệu: `[x]` xong, `[~]` đang làm, `[ ]` chưa làm. Cả A–J đã xong; việc còn lại ở các mục nợ cuối trang.

Coi như chưa biết gì về logging, đi theo hành trình của một dòng log: sinh ra → thu → lưu → xoá → tìm → vẽ → báo → bảo vệ → so sánh. Mỗi checkpoint cần đủ ba thứ: **câu hỏi tự trả lời** (bằng lời mình), **thao tác trên cụm**, **bằng chứng** (lệnh hoặc ảnh). Ghi chú vào `NOTE.md`, cuối ngày chép tóm tắt sang `reports/`.

## Tiến độ tổng

| | Checkpoint | Trạng thái | Mục nợ của mentor xử lý |
|---|---|---|---|
| A | Log sinh ra từ đâu | `[x]` xong 21/12 | |
| B | Hình dạng log (JSON, chữ, đa dòng) | `[x]` xong 21/12 | |
| C | Thu thập: Fluent Bit | `[x]` xong 21/12 | chia index |
| D | Lưu trữ: OpenSearch (index, shard, replica) | `[x]` xong 21/12 | |
| E | Vòng đời: ISM | `[x]` xong 22/12 | ISM đã xoá 3 index ngày 15/12 (kiểm lúc 08:53 VN) |
| F | Truy vấn (Discover, DQL, Lucene) | `[x]` xong 21/12 | phát hiện xung đột mapping `ts` làm rớt log system |
| G | Dashboard, đưa vào Git | `[x]` xong 21/12 | `dashboards/traefik.ndjson` (export.sh, import.sh); biểu đồ status đã tách theo mã (22/12) |
| H | Cảnh báo theo log, ngưỡng từng loại, vào Git | `[x]` xong 22/12 | `monitors/` (401 theo IP, 5xx; `setup-monitors.sh`); ngưỡng app `ERROR` và system còn nợ |
| I | Bảo mật OpenSearch | `[x]` xong 23/12 | bật security; user theo việc (`security/`), mật khẩu qua Vault + ESO, `security/netpol-logging.yaml` |
| J | So sánh Loki và ELK, tổng kết | `[x]` xong 23/12 | Loki vs ELK (`NOTE.md`) |

Làm A–H trước, I để cuối vì có thể làm log ngừng chảy.

## Chi tiết

### A. Log sinh ra từ đâu
- Hỏi: app chỉ `print` ra stdout thì chữ đi đâu? Vì sao `kubectl logs` và Fluent Bit thấy cùng một thứ?
- Làm: SSH vào node, xem `/var/log/pods/`, `/var/log/containers/` (symlink), mở một file, đọc định dạng CRI (`thời gian stream P/F nội dung`); kubelet xoay vòng file; Pod bị xoá thì file mất.
- Chứng: lệnh `ls`/`head` và đoạn giải thích.

### B. Hình dạng log
- Hỏi: log có cấu trúc (JSON) khác log chữ tự do ra sao? Stack trace nhiều dòng gây vấn đề gì?
- Làm: so Traefik access log (JSON), Postgres (chữ), Java (đa dòng) bằng `kubectl logs`.
- Chứng: bảng "nguồn, định dạng, khó parse ở đâu".

### C. Thu thập: Fluent Bit
- Hỏi: INPUT, PARSER, FILTER, OUTPUT làm gì; `Match_Regex` chia index thế nào; filter `kubernetes` lấy nhãn Pod từ đâu (RBAC); log không mất khi OpenSearch chết nhờ gì (buffer, retry, file offset)?
- Làm: đọc `fluent-bit.yaml`, DaemonSet, hostPath; metric cổng 2020; thử tắt OpenSearch một lúc rồi bật lại, xem có mất log không.
- Chứng: sơ đồ pipeline tự vẽ, kết quả thử.

### D. Lưu trữ: OpenSearch
- Hỏi: document, index, shard, replica, mapping, index template; vì sao một node thì replica 0; heap 768m ảnh hưởng gì; `green/yellow/red`?
- Làm: `_cat/indices`, `_cat/shards`, `_cluster/health`, `_mapping`, `_index_template`.
- Chứng: đầu ra kèm giải thích từng cột.

### E. Vòng đời: ISM
- Hỏi: sao không để index lớn mãi; ISM là gì; vì sao chia index theo ngày?
- Làm: `_plugins/_ism/explain/<index>`; xác nhận index quá 7 ngày đã bị xoá (sớm nhất 15/12, kiểm được ngay); đọc `setup-opensearch.sh`.
- Chứng: danh sách index không còn bản quá hạn.

### F. Truy vấn
- Hỏi: index pattern, `@timestamp`; DQL, Lucene, PPL/SQL khác nhau ra sao?
- Làm: tìm 5xx Traefik 1 giờ qua; `ERROR` của app `music`; sự kiện xoá Pod ở `k8s-system-*`; tái hiện một sự cố thật (vd scale `python` về 0).
- Chứng: 3 truy vấn kèm kết quả.

### G. Dashboard
- Hỏi: visualization khác dashboard; saved objects nằm ở đâu?
- Làm: dựng dashboard Traefik (request theo status, top đường dẫn, độ trễ), xuất `ndjson` vào Git.
- Chứng: file trong Git, ảnh dashboard.

### H. Cảnh báo theo log
- Hỏi: monitor khác `PrometheusRule` ở đâu; 3 kiểu monitor (query-level, bucket-level, doc-level); khi nào chuyển log thành metric?
- Làm: đọc monitor hiện có (Traefik, status >= 400 quá 20 trong 5 phút, tạo tay); thêm ngưỡng cho từng loại (Traefik 5xx, app `ERROR`, system); đưa định nghĩa vào Git dạng script gọi REST API; webhook Slack lấy từ Vault.
- Chứng: Slack nhận tin khi gây lỗi thật; script trong Git.

### I. Bảo mật
- Hỏi: security plugin gồm gì (TLS, user, role, tenant); vì sao đang tắt là rủi ro?
- Làm: bật security; user riêng cho Fluent Bit (chỉ ghi `k8s-*`) và cho người xem (chỉ đọc); mật khẩu qua Vault + ESO; NetworkPolicy ns `logging`. Có kế hoạch lùi trước khi làm.
- Chứng: truy cập không đăng nhập bị từ chối; Fluent Bit vẫn ghi được.

### J. So sánh và tổng kết
- Hỏi: Loki (chỉ lập chỉ mục nhãn) khác ELK/OpenSearch (toàn văn) ở tài nguyên, truy vấn, cảnh báo, bảo mật ra sao?
- Làm: dùng số liệu Loki + Alloy đã chạy ở giai đoạn Docker (retention 168h, RAM giới hạn) so với OpenSearch; viết bảng và khuyến nghị cho cụm này (CPU request còn rất ít).
- Chứng: mục "Loki vs ELK" trong `NOTE.md`, report mentor, tự giải thích luồng từ `print` đến tin Slack.

## Việc chờ kiểm chứng và nợ phát hiện (21/12)

**Chờ kiểm chứng (cùng một lần bật máy sau 22/12 08:30 giờ VN):**
- [x] E (22/12 08:53 VN, đã xoá cả 3): các index `k8s-*-2026.12.15` đã bị ISM xoá (so với `~/ism-truoc.txt`); nếu còn thì đọc `_plugins/_ism/explain/<index>` trước khi xoá tay. Bật càng muộn thì xoá càng nhiều (16/12 hết hạn 23/12 08:33, 17/12 hết hạn 24/12 15:21).
- [x] (22/12: index mới là `keyword`, 0 lỗi mapper trong 30 phút ở cả 2 Pod Fluent Bit) Xung đột mapping `ts`: đã `PUT _index_template/k8s-logs` thêm `ts: keyword` (21/12) và sửa `setup-opensearch.sh` cho khớp. Index ngày 21/12 vẫn `float` nên còn rớt log etcd đến hết ngày. Kiểm: `_mapping/field/ts` của index ngày mới phải `keyword`; `kubectl -n logging logs fluent-bit-k55sn --since=30m | grep -c mapper_parsing_exception` phải `0`.

**Nợ ở Fluent Bit (`fluent-bit.yaml`, chưa sửa):**
- `Retry_Limit 5`: lỗi tạm (OpenSearch chưa lên lúc bật máy) làm rớt bản ghi. Lỗi vĩnh viễn (mapping 400) thì thử lại vô ích, nên sửa gốc trước rồi mới nâng giới hạn.
- Không có `DB` ở `tail`: restart thì mất dòng ghi trong lúc vắng mặt.
- `Mem_Buf_Limit 5MB` chỉ đệm RAM, không đệm đĩa (`storage.type filesystem`).
- Không ghép stack trace Java/Node (chỉ `P/F` của containerd); chưa thử parser `java` có sẵn.
- `/health` của python là phần lớn log app, nên lọc bằng filter `grep`.
- `k8s-system` rớt 1329 bản ghi trên node `rke2-server` do lỗi `ts` (xem trên); node `deliver-instance` mất 1. Lần đầu mình chỉ xem số liệu một node, nhớ kiểm cả hai DaemonSet Pod.

**Nợ khác:**
- Cụm OpenSearch `yellow`: 4 shard replica của index Alerting `UNASSIGNED` (cụm 1 node); đặt `number_of_replicas: 0` cho `.opendistro-alerting-*` thì xanh.
- F: dòng "sự kiện xoá Pod ở `k8s-system-*`" không khả thi (xoá Pod là K8s Event, không phải log container). Thay bằng log shutdown của Pod bị xoá ở `k8s-app-*`.
- ISM bước `delete` lỗi quá 3 lần sẽ dừng im lặng: cân nhắc cảnh báo (H) cho index `failed` và đĩa PVC.
- `kube-apiserver` kêu `127.0.0.1:2379 ... operation was canceled` mỗi 30 giây (chưa điều tra).

**Nợ của H (22/12):**
- Mới có ngưỡng cho Traefik (401 ở login theo IP > 10/5 phút; 5xx > 5/5 phút). Chưa có ngưỡng cho log app `ERROR` và log system.
- Chưa gây lỗi lại sau khi `setup-monitors.sh` cập nhật hai monitor; nhánh "tạo mới" của script chưa chạy lần nào (cần cụm trống).
- Ôn lại: monitor document-level, khi nào chuyển log thành metric (mới nghe giảng, chưa tự trả lời).
- App chưa rate-limit đăng nhập: monitor 401 chỉ báo, không chặn.
- `ecr-pull` hết hạn sau 12 giờ đã gây `ImagePullBackOff` khi thử scale `python`; chưa có CronJob làm mới.

**Nợ của I (23/12):**
- HTTP ở 9200: mật khẩu đi trong cụm không mã hoá (TLS mới có ở transport 9300).
- Chứng chỉ node và admin hết hạn 22/12/2027, chưa tự gia hạn; `enforce_hostname_verification: false`.
- Users, roles chỉ nạp từ file ở lần khởi động đầu: sửa sau này phải dùng REST API (sửa file và Secret không đủ).
- Đổi mật khẩu trong Vault không tự đổi trong OpenSearch: phải cập nhật user qua API rồi restart client.
- `netpol-logging.yaml`: egress cổng 443 mở tới `0.0.0.0/0`, nên thêm `ipBlock.except` cho dải nội bộ.
- Chưa gửi thử tin Slack thật sau khi bật security và NetworkPolicy (mới kiểm đường mạng và `dryrun` trước đó).

## Lưu ý
- Thao tác đọc Claude chạy được; ghi vào cụm (`helm upgrade`, tạo monitor, bật security) người dùng chạy.
- CPU request còn ~75m: không thêm workload nặng.
- Stop `rke2-server` và `deliver-instance` khi nghỉ (Vault sealed sau khi bật lại).
