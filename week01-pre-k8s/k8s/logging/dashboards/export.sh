#!/usr/bin/env bash
# Xuất dashboard "Traefik overview" (kèm 3 visualization và index pattern k8s-*) ra traefik.ndjson.
# Cần port-forward trước:
#   kubectl -n logging port-forward svc/dashboards-opensearch-dashboards 5601:5601
# Chỉ đọc, không đổi gì trên cụm. Sau đó `git diff` để xem thay đổi.
set -euo pipefail

DASH="${DASH:-http://localhost:5601}"
DIR="$(cd "$(dirname "$0")" && pwd)"
source "$DIR/../admin-auth.sh"

ID=$(curl -K <(admin_auth) -fsS "$DASH/api/saved_objects/_find?type=dashboard" -H 'osd-xsrf: true' \
  | yq -r '.saved_objects[] | select(.attributes.title=="Traefik overview") | .id')
[ -n "$ID" ] || { echo "không thấy dashboard 'Traefik overview'" >&2; exit 1; }

curl -K <(admin_auth) -fsS -X POST "$DASH/api/saved_objects/_export" \
  -H 'osd-xsrf: true' -H 'Content-Type: application/json' \
  -d "{\"objects\":[{\"type\":\"dashboard\",\"id\":\"$ID\"}],\"includeReferencesDeep\":true}" \
  -o "$DIR/traefik.ndjson"
echo "đã ghi $DIR/traefik.ndjson ($(wc -l < "$DIR/traefik.ndjson") đối tượng)"
