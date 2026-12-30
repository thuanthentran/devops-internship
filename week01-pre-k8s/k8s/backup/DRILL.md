# Diễn tập mất Odoo (đã chạy 30/12)

Mục tiêu: dựng lại Odoo từ backup Velero trên S3 (sang ns khác), đo RTO (mất bao lâu) và RPO (mất bao nhiêu dữ liệu).

```mermaid
flowchart LR
    A["1. tạo record đánh dấu<br/>(sau bản backup)"] --> B["2. tắt Odoo gốc<br/>bấm giờ"]
    B --> C["3. Velero restore<br/>sang ns odoo-restore"]
    C --> D["4. đăng nhập, mở file đính kèm<br/>dừng giờ"]
    D --> E["5. dọn, bật lại Odoo gốc"]
```

## Vì sao tắt Odoo gốc thay vì xoá
- `reclaimPolicy: Delete`: xoá ns `odoo` là mất luôn volume Longhorn.
- Cụm không đủ request để chạy hai bản cùng lúc; scale về 0 thì trả lại chỗ, dữ liệu gốc vẫn còn.

## Lệnh

```bash
# 1. chọn bản backup, rồi tạo thêm 1 record trên UI Odoo (record này dự kiến sẽ mất)
velero backup get | grep odoo

# 2. tắt bản gốc (ghi giờ bắt đầu)
date
kubectl -n odoo scale deploy/odoo sts/odoo-postgres --replicas=0

# 3. restore
velero restore create odoo-drill --from-backup <ten> --namespace-mappings odoo:odoo-restore --wait
kubectl -n odoo-restore get pod,pvc -w

# 4. kiểm tra (ghi giờ kết thúc khi đăng nhập được và mở được file)
kubectl -n odoo-restore port-forward svc/odoo 8069:80

# 5. dọn (đúng tên odoo-restore), bật lại bản gốc
kubectl delete ns odoo-restore
kubectl -n odoo scale sts/odoo-postgres deploy/odoo --replicas=1
```

## Kết quả 30/12

| Mục | Giá trị |
|---|---|
| Bản backup dùng | `odoo-backup`, chạy tay 14:26 (22 giây), 0 lỗi; hook `pg_dump` chạy 1, lỗi 0 |
| Restore | `odoo-drill-rs`, 14:27:36 đến 14:28:26 (50 giây), 0 lỗi, 1 warning (`kube-root-ca.crt` đã có sẵn) |
| RTO | Velero restore 50 giây. Chưa đo trọn thời gian từ lúc tắt đến lúc đăng nhập được |
| RPO | Không đo được: backup chạy tay ngay trước "sự cố". Theo lịch hằng ngày thì tối đa khoảng 24 giờ |
| Contact có ảnh (`Olivia Rodrigo`) | còn trong DB đã restore |
| File ảnh trên volume | còn, 9396 byte, khớp `ir_attachment.file_size` (kiểm bằng lệnh) |
| Volume | 2 PVC mới, Velero (kopia) chép đủ `odoo-data` và `data` |
| Dọn | đã xoá ns `odoo-restore`, đã scale Odoo gốc lên lại |

## Diễn tập tầng database (cùng ngày)
`pg_dump` -> xoá contact trên bản thật -> `pg_restore` vào database phụ `odoo_drill`.
Database phụ có contact đã xoá và không có contact tạo sau lúc dump.
Dump **không chứa file ảnh**: Odoo cất file trong filestore trên volume `odoo`, DB chỉ giữ đường dẫn (`ir_attachment.store_fname`).

## Chưa làm
- Diễn tập theo tầng cho PVC (Longhorn revert) và etcd trong đợt này (đã restore thử trước đó).
- Đo RTO đầy đủ và RPO với bản backup theo lịch.
