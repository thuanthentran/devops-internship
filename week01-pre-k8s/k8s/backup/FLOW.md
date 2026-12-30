# Backup & Restore: flow tổng hợp

## Ai chép cái gì, cất ở đâu

```mermaid
flowchart LR
    subgraph C["Cụm RKE2"]
        E["etcd<br/>object của cụm"]
        N["namespace music, odoo<br/>object + file trong volume"]
        V["volume Longhorn<br/>(Odoo: DB, filestore)"]
        D["Postgres của music"]
    end
    subgraph S["S3 k8s-backup-bucket"]
        S1["etcd/"]
        S2["velero/"]
        S3["longhorn/"]
        S4["kanister/"]
    end
    E -->|"RKE2, 04:00 và 08:00 UTC, giữ 5"| S1
    N -->|"Velero, 03:00 UTC, giữ 72h<br/>Odoo: hook pg_dump trước"| S2
    V -->|"Longhorn RecurringJob, 03:30 UTC, giữ 3"| S3
    D -->|"Kanister, chạy tay"| S4
```

## Hỏng gì thì lấy gì

```mermaid
flowchart TD
    Q{"Mất cái gì?"}
    Q -->|"sai vài dòng dữ liệu"| DB["database: pg_restore từ dump<br/>hoặc Kanister"]
    Q -->|"hỏng một volume"| PV["Longhorn: revert snapshot (đĩa còn)<br/>hoặc restore từ S3"]
    Q -->|"xoá nhầm app / namespace"| NS["Velero restore"]
    Q -->|"hỏng control plane / cả cụm"| ET["restore etcd từ S3<br/>(object, KHÔNG có dữ liệu)"]
    ET --> THEN["mất cả đĩa: thêm Velero hoặc Longhorn<br/>để lấy lại dữ liệu"]
```

## Giám sát backup

```mermaid
flowchart LR
    V[Velero] --> P[Prometheus]
    L["Longhorn<br/>(ServiceMonitor + NetworkPolicy)"] --> P
    K["kube-state-metrics<br/>(CronJob Longhorn)"] --> P
    P -->|"rule-backup.yaml"| A[Alertmanager] --> SL[Slack]
```

## Đã thử thật / chưa thử

| Đã thử | Chưa |
|---|---|
| Velero restore namespace, pg_restore | EBS snapshot |
| Longhorn revert snapshot, restore từ S3 | Backup Vault |
| etcd restore từ S3 | Dựng lại trên máy mới (cần server token) |
| Alert mất kết nối backup target | 4 rule còn lại, alert cho etcd |
| Kanister backup/restore (8/12) | Diễn tập mất hẳn Odoo, đo RPO/RTO |
