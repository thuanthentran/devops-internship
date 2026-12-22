# Từ một cú đăng nhập sai đến tin Slack

```mermaid
flowchart TD
    U([Kẻ dò mật khẩu]) -->|POST /api/auth/login| T[Traefik]
    T -->|401| U
    T -->|ghi 1 dòng JSON| F[Fluent Bit]
    F -->|đẩy| O[(OpenSearch<br/>k8s-traefik-*)]

    O --> M{{"Mỗi 1 phút:<br/>nhìn lại 5 phút"}}
    M --> Q[Lọc: 401 + đường dẫn login]
    Q --> G[Chia nhóm theo IP]
    G --> C{IP này > 10 lần?}
    C -->|Không| Z([Im lặng])
    C -->|Có| N{IP mới vượt ngưỡng?}
    N -->|Không, đã báo rồi| Z
    N -->|Có| S([Tin Slack kèm IP])
```

## So hai đường cảnh báo

```mermaid
flowchart LR
    subgraph LOG[Đường log: AI gọi CÁI GÌ]
        L1[Từng dòng log] --> L2[(OpenSearch)] --> L3[Monitor]
    end
    subgraph METRIC[Đường metric: BAO NHIÊU, còn sống không]
        P1[Con số đã cộng sẵn] --> P2[(Prometheus)] --> P3[PrometheusRule] --> P4[Alertmanager]
    end
    L3 --> S([Slack])
    P4 --> S
```
