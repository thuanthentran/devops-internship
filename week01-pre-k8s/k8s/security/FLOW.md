# Security: flow và cheatsheet

## Bí mật đi từ đâu tới Pod
```mermaid
flowchart LR
    H["người giữ<br/>unseal key + root token"] -->|unseal, ghi| V[("Vault")]
    E["External Secrets Operator"] -->|"đăng nhập bằng ServiceAccount<br/>(Kubernetes auth)"| V
    V -->|"policy chỉ đọc theo ns"| E
    E -->|tạo| S["Secret K8s"] --> P[Pod]
```
Vault chỉ cho controller ESO gọi vào (NetworkPolicy `vault-ingress`).

## Trivy
```mermaid
flowchart LR
    PR["PR / push"] --> C["config-scan<br/>Dockerfile, manifest, Terraform"]
    PR --> I["build -> scan image"]
    C --> OK{ci-ok}
    I --> OK
    I -->|"push main và sạch"| ECR[(ECR)]
```
Ngoại lệ có lý do: `week01-pre-k8s/.trivyignore.yaml`.

## Đã có / còn nợ

| Đã có | Còn nợ |
|---|---|
| Vault + ESO (music, monitoring, logging) | Vault chạy HTTP, 1 mảnh unseal, unseal tay, root token chưa thu hồi |
| NetworkPolicy (music, logging, vault, longhorn metrics) | Odoo: NetworkPolicy + ESO đã viết, chưa apply |
| OpenSearch bật security + TLS transport | HTTP 9200 chưa TLS |
| Trivy image trong CI, Trivy config (mới thêm) | securityContext, ổ EC2 chưa mã hoá |
| IAM role (không access key), OIDC cho CI | Pod không bị chặn egress vẫn mượn được quyền IAM của node |

## Cheatsheet
```bash
# Vault (token nhập ở dấu nhắc, không gõ trên dòng lệnh)
kubectl -n vault exec -it vault-0 -- vault status
kubectl -n vault exec -it vault-0 -- vault operator unseal
kubectl -n vault exec -it vault-0 -- vault login -no-print
kubectl -n vault exec -it vault-0 -- vault kv metadata get secret/music/jwt
kubectl -n vault exec vault-0 -- rm /home/vault/.vault-token

# ESO
kubectl get secretstore,externalsecret -A
kubectl -n music describe externalsecret jwt
kubectl -n music annotate externalsecret jwt force-sync=$(date +%s) --overwrite

# NetworkPolicy
kubectl get netpol -A
kubectl -n <ns> describe netpol <ten>

# Trivy (chạy ở gốc repo)
docker run --rm -v "$PWD/week01-pre-k8s:/src:ro" -w /src aquasec/trivy:0.70.0 \
  config --ignorefile .trivyignore.yaml --severity HIGH,CRITICAL .
```

## Bật khoá cho Odoo (chưa chạy)
```bash
# 1. trong security/: đăng nhập Vault (lệnh trên), rồi
./setup-vault.sh
# 2. chép mật khẩu ĐANG DÙNG vào Vault, không in ra màn hình
kubectl -n odoo get secret odoo-db -o jsonpath='{.data.password}' | base64 -d |
  kubectl -n vault exec -i vault-0 -- vault kv put secret/odoo/odoo-db password=-
kubectl -n vault exec vault-0 -- rm /home/vault/.vault-token
# 3. ESO
kubectl apply -f sa-eso-odoo.yaml -f secretstore-odoo.yaml -f es-odoo.yaml
kubectl -n odoo get externalsecret
# 4. NetworkPolicy, rồi kiểm cả chiều bị chặn
kubectl apply -f netpol-odoo.yaml
```
