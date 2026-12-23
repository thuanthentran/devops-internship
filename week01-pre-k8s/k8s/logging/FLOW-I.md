# I. Bảo mật OpenSearch

## 1. Bây giờ: không ai phải xưng tên

```mermaid
flowchart LR
    FB["Fluent Bit"] -->|ghi log| OS[("OpenSearch :9200")]
    DB["Dashboards"] -->|đọc, tạo monitor| OS
    X["Pod bất kỳ trong cụm"] -.->|"đọc log, xoá index,<br/>xem webhook Slack"| OS
    OS -->|monitor| SL["Slack"]

    style X stroke:#d33,stroke-width:2px
```

## 2. Đích đến: hai lớp chặn

```mermaid
flowchart LR
    X["Pod lạ"] -.->|timeout| NP
    FB["Fluent Bit<br/>user: chỉ ghi k8s-*"] --> NP
    DB["Dashboards<br/>user hệ thống"] --> NP
    NP{"Lớp 1: NetworkPolicy<br/>Pod này được vào không?"} --> SEC
    SEC{"Lớp 2: security plugin<br/>Bạn là ai? Được làm gì?"} --> OS[("OpenSearch")]
    V["Vault"] --> ESO["ESO"] --> S["Secret chứa mật khẩu"]
    S -.-> FB
    S -.-> DB
```

## 3. Thứ tự làm và đường lùi

```mermaid
flowchart TD
    A["1. Ghi lại trạng thái đang chạy<br/>helm get values, helm history"] --> B["2. Mật khẩu vào Vault, ESO tạo Secret"]
    B --> C["3. Chứng chỉ TLS và cấu hình user, role"]
    C --> D["4. Bật security trên OpenSearch"]
    D --> E["5. Cho Fluent Bit, Dashboards,<br/>2 script đăng nhập"]
    E --> F{"Log mới có vào không?"}
    F -->|Có| G["6. Thêm NetworkPolicy, kiểm lại"]
    F -->|Không, sửa mãi chưa được| R["Lùi: helm rollback các release"]
```

Từ bước 4 đến hết bước 5, Fluent Bit bị từ chối nên log tạm ngừng vào.
