#!/usr/bin/env bash
# Cấu hình Vault cho ns music, monitoring và logging: KV v2, policy chỉ đọc, Kubernetes auth và role cho ESO.
# Không chứa bí mật, chạy lại được.
#
# Trước khi chạy (làm tay):
#   kubectl -n vault exec -it vault-0 -- vault operator init -key-shares=1 -key-threshold=1  # chỉ cụm mới
#   kubectl -n vault exec -it vault-0 -- vault operator unseal     # sau MỖI lần Pod restart
#   kubectl -n vault exec -it vault-0 -- vault login -no-print     # dán root token ở dấu nhắc
# Sau khi chạy:
#   - Cụm mới: ghi bí mật vào secret/music/<tên Secret K8s> (tên khoá xem security/es-music.yaml)
#   - ns logging: secret/logging/<fluentbit|dashboards|admin|viewer>-opensearch, khoá password
#   - Xoá token: kubectl -n vault exec vault-0 -- rm /home/vault/.vault-token
set -euo pipefail
cd "$(dirname "$0")"

v() { kubectl -n vault exec -i vault-0 -- vault "$@"; }

if ! v secrets list | grep -q '^secret/'; then
  v secrets enable -path=secret -version=2 kv
fi

v policy write eso-music - < policy-eso-music.hcl
v policy write eso-monitoring - < policy-eso-monitoring.hcl
v policy write eso-logging - < policy-eso-logging.hcl
v policy write eso-odoo - < policy-eso-odoo.hcl

if ! v auth list | grep -q '^kubernetes/'; then
  v auth enable kubernetes
fi
v write auth/kubernetes/config kubernetes_host=https://kubernetes.default.svc:443

v write auth/kubernetes/role/eso-music \
  bound_service_account_names=eso-music \
  bound_service_account_namespaces=music \
  audience=vault policies=eso-music ttl=1h

v write auth/kubernetes/role/eso-monitoring \
  bound_service_account_names=eso-monitoring \
  bound_service_account_namespaces=monitoring \
  audience=vault policies=eso-monitoring ttl=1h

v write auth/kubernetes/role/eso-logging \
  bound_service_account_names=eso-logging \
  bound_service_account_namespaces=logging \
  audience=vault policies=eso-logging ttl=1h

v write auth/kubernetes/role/eso-odoo \
  bound_service_account_names=eso-odoo \
  bound_service_account_namespaces=odoo \
  audience=vault policies=eso-odoo ttl=1h
