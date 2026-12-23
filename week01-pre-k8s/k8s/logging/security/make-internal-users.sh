#!/usr/bin/env bash
# Sinh internal_users.yml (user + hash bcrypt) cho security plugin của OpenSearch.
# File kết quả nằm NGOÀI repo. Mật khẩu không hiện ra màn hình, không nằm trong tham số lệnh.
#   - admin, fluentbit, kibanaserver: lấy từ Secret do ESO đồng bộ (ns logging)
#   - viewer: gõ tay, phải trùng với secret/logging/viewer-opensearch trong Vault
set -euo pipefail
umask 077
OUT="${OUT:-$HOME/certs/opensearch/internal_users.yml}"

from_secret() { kubectl -n logging get secret "$1" -o jsonpath='{.data.password}' | base64 -d; }

# đọc mật khẩu từ stdin, in ra hash (chạy công cụ hash.sh có sẵn trong Pod OpenSearch)
hash_password() {
  kubectl -n logging exec -i opensearch-cluster-master-0 -c opensearch -- sh -c \
    'IFS= read -r P; export P; /usr/share/opensearch/plugins/opensearch-security/tools/hash.sh -env P' |
    grep '^\$2'
}

user() { # tên, mật khẩu, [backend_role]
  [ -n "$2" ] || { echo "Mật khẩu của $1 rỗng" >&2; exit 1; }
  local h
  h=$(printf '%s\n' "$2" | hash_password)
  # reserved: false để sau này còn đổi được mật khẩu qua REST API
  printf '\n%s:\n  hash: "%s"\n  reserved: false\n' "$1" "$h"
  if [ -n "${3:-}" ]; then printf '  backend_roles:\n  - "%s"\n' "$3"; fi
}

read -rsp 'Mật khẩu viewer: ' VIEWER; echo
read -rsp 'Gõ lại: ' AGAIN; echo
[ "$VIEWER" = "$AGAIN" ] || { echo "Hai lần gõ không khớp" >&2; exit 1; }

{
  printf '_meta:\n  type: "internalusers"\n  config_version: 2\n'
  user admin "$(from_secret admin-opensearch)" admin # backend_role admin -> all_access
  user kibanaserver "$(from_secret dashboards-opensearch)"
  user fluentbit "$(from_secret fluentbit-opensearch)"
  user viewer "$VIEWER"
} >"$OUT.tmp"
mv "$OUT.tmp" "$OUT"
echo "Đã ghi $OUT"
