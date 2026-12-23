# Ghi chú Logging

## Đường đi của một lần đăng nhập sai

```mermaid
flowchart TD
    A["Traefik in access log ra stdout"] --> B["containerd ghi file<br/>/var/log/containers/..."]
    B --> C["Fluent Bit (DaemonSet)<br/>đọc đuôi file, tách JSON, gắn tên Pod"]
    C -->|"HTTP 9200<br/>user fluentbit + mật khẩu<br/>không mã hoá"| D["OpenSearch"]
    D --> E["index k8s-traefik-YYYY.MM.DD"]
    E --> F["monitor: cùng 1 IP<br/>trên 10 lần 401 trong 5 phút"]
    F -->|"HTTPS 443"| G["Slack"]
    E -.->|"sau 7 ngày"| H["ISM xoá index"]
```

Nhớ: **9200 cho khách** (Fluent Bit, Dashboards, script), **9300 cho node nói với node** (TLS).

## Loki vs ELK/OpenSearch

OpenSearch lập chỉ mục mọi trường lúc ghi. Loki chỉ lập chỉ mục nhãn, nội dung nén thành chunk và đọc lúc hỏi.

### Số đo

| | OpenSearch (K8s, 23/12) | Loki (Docker, 1/12) |
|---|---|---|
| Lưu trữ | 1328 MiB | 60 MiB |
| Thu thập | 2 × 8 MiB (Fluent Bit) | 63 MiB (Alloy) |
| Giao diện | 236 MiB (Dashboards) | dùng chung Grafana |
| Tổng phần riêng | ~1,6 GiB | ~0,12 GiB |
| Giữ log | 7 ngày | 7 ngày |

**Không so ngang được:** Loki khi đó chỉ gom log vài container trên một máy, OpenSearch gom cả cụm (ngày 22/12 khoảng 70 nghìn dòng). 768 MiB của OpenSearch là heap JVM cấp sẵn, ít log vẫn tốn.

### Câu hỏi

**1. Tìm "IP nào đăng nhập sai nhiều nhất" thì bên nào dễ hơn?**
OpenSearch: nhanh hơn nhờ chỉ mục ngược và trường đã có kiểu (mapping), đếm theo IP bằng cách bấm chọn trong Visualize. Loki phải giải nén và đọc từng dòng, gõ LogQL (giống PromQL):

```
topk(5, sum by (ClientHost) (count_over_time({container="traefik"} | json | DownstreamStatus="401" [5m])))
```

**2. Vì sao với Loki không đặt `client_ip` làm nhãn?**
High cardinality: quá nhiều giá trị khác nhau. Mỗi tổ hợp nhãn là một stream riêng, nhiều IP thành rất nhiều stream vụn, nén kém và chỉ mục phình to.

**3. Cảnh báo theo log đi đường nào ra Slack?**
OpenSearch: monitor gọi thẳng webhook. Loki: ruler chạy rule LogQL, gửi vào Alertmanager (đã có sẵn), dùng chung route, gộp tin và silence với cảnh báo metric. Loki có chart riêng, không phải subchart của `kube-prometheus-stack`.

**4. Bảo mật.**
OpenSearch: bật security plugin, user và role riêng cho từng client, mật khẩu qua Vault + ESO, NetworkPolicy, TLS ở transport 9300. Cổng 9200 vẫn là HTTP. Loki không tự có đăng nhập: cần reverse proxy phía trước và NetworkPolicy (`auth_enabled` chỉ tách tenant qua header).

**5. Cụm này chọn bên nào?**
Xét tài nguyên thì Loki hợp hơn: cụm nhỏ, ít khi truy vấn, lab không ai bị ảnh hưởng khi log lỗi. OpenSearch đáng dùng khi stack ứng dụng dày lên và cần tìm, phân tích sâu. Hiện vẫn giữ OpenSearch vì lộ trình mentor yêu cầu; Loki là phương án nếu thiếu tài nguyên.
