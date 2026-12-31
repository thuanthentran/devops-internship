# Cheatsheet Backup & Restore

Lệnh `kubectl`/`velero` chạy trên dev box; lệnh `rke2` chạy trên `rke2-server`.

## Xem nhanh mọi lớp
```bash
velero backup get
velero schedule get
kubectl -n longhorn-system get backups.longhorn.io,recurringjobs.longhorn.io
kubectl -n longhorn-system get backuptargets.longhorn.io
kubectl get etcdsnapshotfiles
aws s3 ls s3://k8s-backup-bucket-380085/
```

## Velero (namespace)
```bash
velero backup create odoo-tay --include-namespaces odoo --wait
velero backup create --from-schedule velero-odoo-daily
velero backup describe <ten> --details
velero backup logs <ten>
velero restore create --from-backup <ten> --namespace-mappings odoo:odoo-restore
velero restore describe <ten-restore>
```

## Database
```bash
# dump tay (hook Velero tạo /var/lib/postgresql/odoo.dump trong Pod)
kubectl -n odoo exec odoo-postgres-0 -- pg_dump -U odoo -d odoo -Fc -f /var/lib/postgresql/tay.dump
# restore vào database MỚI để đối chiếu
kubectl -n odoo exec odoo-postgres-0 -- createdb -U odoo odoo_from_dump
kubectl -n odoo exec odoo-postgres-0 -- pg_restore -U odoo -d odoo_from_dump /var/lib/postgresql/odoo.dump
# music: Kanister
kubectl create -f backup/actionset-backup.yaml
kubectl create -f backup/actionset-restore.yaml   # tạo database music-restore
kubectl -n kanister get actionsets.cr.kanister.io
```

## Longhorn (volume)
Snapshot = cùng đĩa, quay lại nhanh, mất đĩa là mất. Backup = lên S3.

- Snapshot tay: tạo CR `Snapshot` (`spec.volume: <pv>`) hoặc trên UI.
- Revert: scale app về 0 -> attach volume ở maintenance mode trên UI -> revert -> detach -> scale lên.
- Restore từ S3: StorageClass mới có `parameters.fromBackup`, rồi PVC cùng kích thước.

```bash
kubectl -n longhorn-system get backups.longhorn.io <ten> -o jsonpath='{.status.url}'
```
```yaml
apiVersion: storage.k8s.io/v1
kind: StorageClass
metadata: { name: longhorn-restore }
provisioner: driver.longhorn.io
parameters:
  numberOfReplicas: "1"
  fromBackup: "<url ở trên>"
```

## etcd (RKE2)
```bash
sudo rke2 etcd-snapshot save --name <ten>
sudo rke2 etcd-snapshot ls
# restore
sudo systemctl stop rke2-server
sudo rke2 server --cluster-reset --cluster-reset-restore-path=<ten file trên S3>
sudo systemctl start rke2-server
# lấy bản local: thêm --etcd-s3=false và ghi đường dẫn đầy đủ
```
Máy mới cần thêm `--token` (lấy từ `/var/lib/rancher/rke2/server/token` của máy cũ).

## etcd kiểu CKA (kubeadm)
```bash
etcdctl --endpoints=https://127.0.0.1:2379 \
  --cacert=<ca> --cert=<client crt> --key=<client key> \
  snapshot save /backup/snap.db
etcdutl snapshot status /backup/snap.db -w table
etcdutl snapshot restore /backup/snap.db --data-dir /var/lib/etcd-restore
# rồi trỏ etcd sang thư mục mới (hostPath trong manifest, hoặc --data-dir của systemd unit)
```
Trên cụm này cert ở `/var/lib/rancher/rke2/server/tls/etcd/server-{ca.crt,client.crt,client.key}`.

## Vault (lịch `velero-vault-daily`)
```bash
velero backup create --from-schedule velero-vault-daily --wait
# restore thử sang namespace khác
velero restore create --from-backup <ten> --namespace-mappings vault:vault-restore --wait
kubectl -n vault-restore exec -it vault-0 -- vault operator unseal   # key cũ
kubectl delete ns vault-restore                                       # KHÔNG phải ns vault
```
Backup chứa dữ liệu Vault đã mã hoá; thiếu unseal key thì không mở được.

Muốn app dùng bản ở `vault-restore` (chưa thử): thêm SA `vault-restore/vault` vào
ClusterRoleBinding `vault-server-binding` (để Vault gọi được TokenReview) và đổi `server:`
trong các SecretStore. Restore đúng tên ns `vault` thì không phải sửa gì ngoài unseal.

## EBS (cả máy)
Policy DLM ở `terraform/dlm.tf`, chụp instance có tag `Backup=daily`. Snapshot chỉ lưu block đã ghi,
các bản sau chỉ lưu phần thay đổi.
```bash
aws dlm get-lifecycle-policies
aws ec2 describe-snapshots --owner-ids self
# chụp tay mọi ổ của một instance
aws ec2 create-snapshots --instance-specification InstanceId=<id> --copy-tags-from-source volume
# restore thử: volume phải cùng AZ với máy sẽ gắn
aws ec2 create-volume --availability-zone <az> --snapshot-id <snap> --volume-type gp3
aws ec2 attach-volume --volume-id <vol> --instance-id <id> --device /dev/sdf
sudo mount -o ro,noload /dev/nvme1n1p1 /mnt/restore   # xem lsblk trước
# dọn
sudo umount /mnt/restore
aws ec2 detach-volume --volume-id <vol>
aws ec2 delete-volume --volume-id <vol>
```
Không `cat` file trong volume restore (có token RKE2, cert); không reboot khi còn gắn.
