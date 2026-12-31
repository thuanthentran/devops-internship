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

## Chưa làm (tính đến 30/12)
- Đo RTO đầy đủ và RPO với bản backup theo lịch.

# Diễn tập 31/12: StatefulSet, Longhorn, Kanister, Vault

## 1. StatefulSet ghép Pod với PVC theo tên
`sts-demo.yaml`, ns `sts-demo`, 3 replica; mỗi Pod ghi hostname và giờ vào `/data/id.txt`, chỉ khi file chưa có.

- PVC: `<volumeClaimTemplate>-<sts>-<số thứ tự>`, ở đây `data-web-0|1|2`.
- Xoá Pod `web-1`: Pod mới gắn lại đúng PVC cũ, nội dung file không đổi.

## 2. Longhorn: hai cách restore volume của `web-1`

Trước khi làm hỏng: `sync`, chụp snapshot, tạo backup lên S3.

```mermaid
flowchart LR
    subgraph A["A. volume còn"]
        A1["scale 1"] --> A2["attach Maintenance"] --> A3["revert snapshot"] --> A4["detach, scale 3"]
    end
    subgraph B["B. volume mất"]
        B1["scale 1, xoá PVC"] --> B2["restore từ S3"] --> B3["PVC tên data-web-1"] --> B4["scale 3"]
    end
```

| Cách | Kết quả |
|---|---|
| A. Revert snapshot | `web-1` có lại nội dung cũ, `web-0` và `web-2` không đổi |
| B. Restore từ S3 | có lại nội dung cũ trên volume mới |

- Muốn gỡ volume của `web-1` phải scale về 1, nên `web-2` cũng bị tắt theo (dữ liệu còn).
- **Lỗi đã gặp ở cách B:** tạo PVC sai tên (`restore-latest-pvc-web-1`) nên StatefulSet tạo `data-web-1` mới, **rỗng**, không báo lỗi gì.
- Sửa: xoá cả hai PVC; PV restore (`Retain`) thành `Released`; gỡ `spec.claimRef`; tạo PVC `data-web-1` với `volumeName` trỏ vào PV đó.

## 3. Kanister chạy theo lịch

```mermaid
flowchart LR
    C["CronJob"] -->|"kubectl create"| A["ActionSet"] --> K["Kanister"] --> S[("S3: music-ngày-giờ.dump")]
```

- File: `cronjob-kanister.yaml`, `sa-`, `role-`, `rolebinding-kanister-cron.yaml`. SA chỉ có quyền `create actionsets` trong ns `kanister`.
- Thử với lịch 5 phút: các lượt tự chạy ra file riêng. Lịch hiện tại `0 14 * * *`, giờ VN.
- Restore thử: thêm genre `indiepop` (07:48 UTC), restore `music-20261231-0755.dump` vào `music-restore`, dòng đó có trong bản restore.
- `Job Complete` chỉ nghĩa là đã tạo ActionSet; kết quả backup xem ở `state` của ActionSet.
- Restore lần hai khi `music-restore` còn tồn tại thì `failed` ở `createdb`, không ghi đè.
- Lỗi đã gặp: viết `* 14 * * *` là chạy mỗi phút trong giờ 14.
- Còn nợ: file trong `kanister/` và ActionSet cũ tích mãi; lịch chỉ chạy khi máy đang bật.

## 4. ESO đọc từ Vault đã restore
Restore `velero-vault-daily-20261231030037` (bản tự chạy theo lịch) sang ns `vault-restore`, unseal bằng key cũ.
Thêm `SecretStore` `vault-restore` và `ExternalSecret` `restore-test` (`security/vault-restore.yaml`, `security/vault-restore-test.yaml`).

- **Lỗi:** `SecretStore` `InvalidProviderConfig`, log ESO báo `403 permission denied` khi đăng nhập.
- **Nguyên nhân:** `ClusterRoleBinding` `vault-server-binding` đã tồn tại nên Velero bỏ qua (chỉ ghi ở `Warnings`, restore vẫn `Completed`). SA `vault-restore:vault` không có `system:auth-delegator`.
- **Sửa:** tạo binding thứ hai, tên khác:
  `kubectl create clusterrolebinding vault-restore-auth-delegator --clusterrole=system:auth-delegator --serviceaccount=vault-restore:vault`
- **Kết quả:** `SecretSynced`, mã băm giá trị trùng với Secret thật.
- Đã dọn: `ExternalSecret`, `SecretStore`, binding, ns `vault-restore`.
- Restore về đúng ns `vault` trên cụm mới thì không gặp lỗi này.

## 5. etcd (RKE2, 1 control plane)

```mermaid
flowchart LR
    A["snapshot drill3112"] --> B["tạo ns danh-dau"] --> C["stop rke2-server"] --> D["cluster-reset + restore-path"] --> E["start"]
```

```bash
# trên rke2-server
sudo rke2 etcd-snapshot save --name drill3112
sudo rke2 etcd-snapshot ls
# tạo vật đánh dấu SAU snapshot
sudo systemctl stop rke2-server
sudo rke2 server --cluster-reset --cluster-reset-restore-path=<ten day du>
sudo systemctl start rke2-server
```

| Kiểm sau restore | Kết quả |
|---|---|
| Snapshot | `drill3112`, 16:06 giờ VN, có cả local và S3 |
| ns `danh-dau` | `NotFound` |
| Node | 2 `Ready` |
| Pod `etcd`, `kube-apiserver` | được tạo lại |
| `ExternalSecret` ns `music` | 8/8 `SecretSynced` |
| `vault-0` | `RESTARTS 0`, **không bị seal** |

- Restore thay toàn bộ dữ liệu etcd bằng bản chụp, không gộp: object tạo sau snapshot đều mất.
- Dừng `rke2-server` không giết container, nhưng không còn ai quản lý chúng.
- Vault không seal vì tiến trình không khởi động lại; etcd không chứa RAM của container hay dữ liệu trong volume.

## Chưa làm
- Đo RTO và RPO cho các bài trên.
