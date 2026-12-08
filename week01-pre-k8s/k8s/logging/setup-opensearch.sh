#!/usr/bin/env bash
# Cấu hình OpenSearch không nằm trong Helm (lưu trong PVC). Chạy sau khi cài chart,
# hoặc khi dựng lại từ PVC trống. Chạy lại nhiều lần được.
set -euo pipefail

os() { # os METHOD PATH [JSON]
  local args=(-sS --fail-with-body -X "$1" "localhost:9200/$2")
  [[ $# -gt 2 ]] && args+=(-H 'Content-Type: application/json' -d "$3")
  kubectl -n logging exec opensearch-cluster-master-0 -c opensearch -- curl "${args[@]}"
  echo
}

# 1. Index log mới: 1 shard, không bản sao (cụm chỉ có 1 node)
os PUT _index_template/k8s-logs \
  '{"index_patterns":["k8s-*"],"template":{"settings":{"number_of_shards":1,"number_of_replicas":0}}}'

# 2. ISM: xoá index k8s-* sau 3 ngày. Policy đã có thì bỏ qua (muốn sửa phải kèm if_seq_no)
if os GET _plugins/_ism/policies/k8s-retention >/dev/null 2>&1; then
  echo "policy k8s-retention đã có, bỏ qua"
else
  os PUT _plugins/_ism/policies/k8s-retention '{"policy":{"description":"delete k8s logs after 3 days","default_state":"hot",
    "states":[
      {"name":"hot","actions":[],"transitions":[{"state_name":"delete","conditions":{"min_index_age":"3d"}}]},
      {"name":"delete","actions":[{"delete":{}}],"transitions":[]}],
    "ism_template":[{"index_patterns":["k8s-*"],"priority":1}]}}'
fi

# 3. Gắn policy vào index đã tồn tại (index mới được ism_template tự gắn)
os POST '_plugins/_ism/add/k8s-*' '{"policy_id":"k8s-retention"}'

# 4. Index nội bộ của ISM cũng không đòi bản sao, tránh cụm yellow
os PUT .opendistro-ism-config/_settings '{"index":{"auto_expand_replicas":false,"number_of_replicas":0}}'
os PUT _cluster/settings '{"persistent":{"plugins.index_state_management.history.number_of_replicas":0}}'
