# Không chạy trực tiếp: được `source` bởi các script cần đăng nhập OpenSearch/Dashboards.
# Đọc mật khẩu user admin từ Secret admin-opensearch (ESO đồng bộ từ Vault).
# admin_auth in ra cấu hình cho `curl -K`, nên mật khẩu không xuất hiện trên dòng lệnh
# (`ps` không thấy): printf là lệnh có sẵn của bash, không tạo tiến trình riêng.
_admin_pw=$(kubectl -n logging get secret admin-opensearch -o jsonpath='{.data.password}' | base64 -d)
[ -n "$_admin_pw" ] || { echo "Secret admin-opensearch không có khoá password" >&2; exit 1; }
_admin_pw=${_admin_pw//\\/\\\\}
_admin_pw=${_admin_pw//\"/\\\"}

admin_auth() { printf 'user = "admin:%s"\n' "$_admin_pw"; }
