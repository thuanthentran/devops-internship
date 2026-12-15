# Ngày 1: CRD và Prometheus Operator

Ghi chú sơ đồ cho checkpoint A (CRD) và phần đầu checkpoint B (nâng cấp v77 lên v95).

## 1. CRD và CR: bản thiết kế và đối tượng thật

Giống SQL Server: CRD là `CREATE TABLE`, CR là một dòng dữ liệu.

```mermaid
flowchart LR
    subgraph CRD["CRD: định nghĩa loại mới, 10 cái, cài 7/12"]
        c1["prometheuses"]
        c2["alertmanagers"]
        c3["servicemonitors"]
        c4["podmonitors"]
        c5["prometheusrules"]
        c6["probes"]
        c7["scrapeconfigs"]
        c8["alertmanagerconfigs"]
        c9["prometheusagents"]
        c10["thanosrulers"]
    end
    subgraph CR["CR: đối tượng thật trong cụm"]
        r1["1 Prometheus: kps-prometheus"]
        r2["1 Alertmanager"]
        r3["9 ServiceMonitor, chart sinh ra"]
        r4["1 PodMonitor: podmonitor-traefik"]
        r5["32 PrometheusRule, gồm music-traffic, music-infra"]
        r6["0 Probe: dùng ở Ngày 4"]
    end
    c1 --> r1
    c2 --> r2
    c3 --> r3
    c4 --> r4
    c5 --> r5
    c6 --> r6
```

Xoá một CRD thì mọi CR thuộc loại đó bị xoá theo, giống `DROP TABLE`.

## 2. CR mang thông tin, Operator dựng tài nguyên

Mũi tên là **thông tin chảy đi đâu**, không phải ai gọi ai. CR chỉ nằm trong etcd; Operator tự theo dõi (watch) qua API server.

```mermaid
flowchart LR
    subgraph IN["CR: bạn hoặc Helm tạo"]
        P["CR<br/>Prometheus"]
        SM["ServiceMonitor<br/>PodMonitor"]
        PR["Prometheus<br/>Rule"]
    end

    OP(["Operator"])

    subgraph OUT["Resource thường: Operator tạo"]
        STS["StatefulSet"]
        CFG["Secret<br/>config"]
        RULE["ConfigMap<br/>rule"]
    end

    POD["Pod<br/>Prometheus"]

    P -->|"dựng server"| OP
    SM -->|"scrape gì"| OP
    PR -->|"báo khi nào"| OP

    OP --> STS
    OP --> CFG
    OP --> RULE

    STS -->|"K8s tạo"| POD
    CFG -->|"đọc"| POD
    RULE -->|"đọc"| POD
```

| Bước | Ai làm |
|---|---|
| Tạo CR | Bạn, hoặc Helm (chart) |
| Lưu CR, kiểm schema | API server |
| CR → StatefulSet, Secret, ConfigMap | Prometheus Operator |
| StatefulSet → Pod | Controller có sẵn của K8s |
| Scrape metric (chủ động kéo), tính rule | Prometheus trong Pod |

Prometheus không biết CR là gì, nó chỉ đọc file cấu hình được gắn vào Pod. Kết quả xem ở `/targets` và `/alerts`.

## 3. Prometheus chọn CR nào

Từ CR `kps-prometheus` (đã kiểm bằng `kubectl get prometheus -o yaml`):

```mermaid
flowchart LR
    CR1["CR có label release: kps<br/>ở namespace bất kỳ"]
    CR2["CR thiếu label release: kps"]
    SEL{"serviceMonitorSelector<br/>podMonitorSelector<br/>ruleSelector<br/>matchLabels release: kps<br/>NamespaceSelector rỗng"}
    OK["Được nạp, hiện ở /targets"]
    NO["Bị bỏ qua, KHÔNG báo lỗi"]
    CR1 --> SEL
    CR2 --> SEL
    SEL -->|khớp| OK
    SEL -->|không khớp| NO
```

Selector giống mệnh đề `WHERE release = 'kps'`. NamespaceSelector rỗng nghĩa là không lọc theo namespace.

## 4. Bẫy nâng cấp: Helm không cập nhật CRD

Hai chart đều để CRD trong subchart `charts/crds/crds/`. Thư mục tên `crds/` được Helm xử lý riêng: chỉ tạo lúc `install`, không đụng lúc `upgrade`.

| | chart 77.0.2 | chart 94.5.0 |
|---|---|---|
| Operator (`appVersion`) | v0.85.0 | v0.95.2 |
| `operator.prometheus.io/version` trên CRD | 0.85.0 | 0.95.2 |

```mermaid
flowchart TD
    A["helm install v77<br/>CRD 0.85.0, Operator 0.85.0"]
    B["helm upgrade --install v95"]
    C["Operator lên 0.95.2"]
    D["CRD VẪN LÀ 0.85.0<br/>Helm không cập nhật"]
    E["Lệch phiên bản:<br/>CRD thiếu trường mới"]
    F["Cách sửa:<br/>kubectl apply --server-side CRD của v95<br/>trước khi upgrade<br/>hoặc crds.upgradeJob.enabled"]
    A --> B
    B --> C
    B --> D
    C --> E
    D --> E
    E --> F
```

Vì sao Helm cố ý không tự cập nhật hay xoá CRD: xoá CRD là xoá mọi CR của loại đó trên cả cụm, còn schema mới có thể bỏ trường mà CR cũ đang dùng.

## 5. Kế hoạch lab B (chưa làm)

```mermaid
flowchart TD
    S0["Lưu trạng thái hiện tại<br/>helm get values, kiểm Secret grafana-admin, alertmanager-slack"]
    S1["helm uninstall kps"]
    S2["Xoá 10 CRD bằng tay<br/>mất mọi CR"]
    S3["Cài v77.14.0 sạch<br/>release kps, ns monitoring"]
    S4["Apply lại từ Git<br/>rule-traefik, rule-infra, podmonitor-traefik"]
    S5["Học bản 77"]
    S6["Apply CRD của v95.0.0"]
    S7["helm upgrade --install v95.0.0<br/>kèm values.yaml"]
    S8["Kiểm: /targets, /alerts, Slack"]
    S0 --> S1 --> S2 --> S3 --> S4 --> S5 --> S6 --> S7 --> S8
```
