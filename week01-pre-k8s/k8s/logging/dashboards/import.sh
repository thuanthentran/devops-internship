#!/usr/bin/env bash
# Nhập (hoặc nhập lại) dashboard Traefik vào OpenSearch Dashboards.
# Cần port-forward trước:
#   kubectl -n logging port-forward svc/dashboards-opensearch-dashboards 5601:5601
# overwrite=true: chạy lại nhiều lần không sinh bản trùng (khoá theo id).
# Xuất lại sau khi sửa trên UI: xem export.sh
set -euo pipefail

DASH="${DASH:-http://localhost:5601}"
DIR="$(cd "$(dirname "$0")" && pwd)"
source "$DIR/../admin-auth.sh"

curl -K <(admin_auth) -fsS -X POST "$DASH/api/saved_objects/_import?overwrite=true" \
  -H 'osd-xsrf: true' \
  --form file=@"$DIR/traefik.ndjson"
echo
