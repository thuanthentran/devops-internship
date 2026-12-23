#!/usr/bin/env bash
# Tạo hoặc cập nhật channel Slack và các monitor (*.json cùng thư mục) trong OpenSearch.
# Chạy lại được: tìm theo TÊN, có thì cập nhật, chưa có thì tạo.
# Webhook lấy từ Secret alertmanager-slack (ESO đồng bộ từ Vault), không nằm trong Git
# và không xuất hiện trên dòng lệnh.
# Cần port-forward trước:
#   kubectl -n logging port-forward svc/opensearch-cluster-master 9200:9200
set -euo pipefail

OS="${OS:-http://localhost:9200}"
CHANNEL="${CHANNEL:-Slack}"
DIR="$(cd "$(dirname "$0")" && pwd)"
source "$DIR/../admin-auth.sh"

os() { curl -K <(admin_auth) -fsS -H 'Content-Type: application/json' "$@"; }

# 1. Channel Slack
channel_id=$(os "$OS/_plugins/_notifications/configs" \
  | jq -r --arg n "$CHANNEL" 'first(.config_list[] | select(.config.name == $n) | .config_id) // empty')

channel_body() {
  kubectl -n monitoring get secret alertmanager-slack -o jsonpath='{.data.url}' \
    | base64 -d \
    | jq -Rs --arg n "$CHANNEL" \
        '{config: {name: $n, description: "Alert for slack", config_type: "slack", is_enabled: true, slack: {url: rtrimstr("\n")}}}'
}

if [ -n "$channel_id" ]; then
  channel_body | os -X PUT "$OS/_plugins/_notifications/configs/$channel_id" --data-binary @- >/dev/null
  echo "cập nhật channel $CHANNEL ($channel_id)"
else
  channel_id=$(channel_body | os -X POST "$OS/_plugins/_notifications/configs" --data-binary @- | jq -r .config_id)
  echo "tạo channel $CHANNEL ($channel_id)"
fi

# 2. Monitor
# Cụm mới chưa có index của Alerting thì _search lỗi 404: coi như chưa có monitor nào.
existing=$(curl -K <(admin_auth) -sS -H 'Content-Type: application/json' "$OS/_plugins/_alerting/monitors/_search" \
  -d '{"size":100,"query":{"match_all":{}}}')

for file in "$DIR"/*.json; do
  name=$(jq -r .name "$file")
  id=$(jq -r --arg n "$name" 'first(.hits.hits[]? | select(._source.name == $n) | ._id) // empty' <<<"$existing")
  body=$(jq --arg c "$channel_id" 'walk(if . == "__CHANNEL_ID__" then $c else . end)' "$file")

  if [ -n "$id" ]; then
    os -X PUT "$OS/_plugins/_alerting/monitors/$id" -d "$body" >/dev/null
    echo "cập nhật monitor $name ($id)"
  else
    id=$(os -X POST "$OS/_plugins/_alerting/monitors" -d "$body" | jq -r ._id)
    echo "tạo monitor $name ($id)"
  fi
done
