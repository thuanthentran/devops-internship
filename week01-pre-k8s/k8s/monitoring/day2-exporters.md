# Ngày 2: exporter mặc định

## 1. node-exporter đọc gì từ node

node-exporter là một Pod nhưng phải nhìn được **node**. Các mount và cờ `host*` trong DaemonSet có đúng một mục đích: đưa node vào tầm nhìn của Pod.

```mermaid
flowchart LR
  subgraph NODE[Node]
    K[Kernel]
    P[/proc]
    S[/sys]
    D[Ổ ext4 và vfat]
    N[Card mạng ens5]
  end
  subgraph POD[Pod node-exporter]
    NE[node-exporter]
  end
  K --> P
  K --> S
  K --> N
  P -- mount host/proc --> NE
  S -- mount host/sys --> NE
  D -- mount host/root --> NE
  N -- hostNetwork --> NE
  NE -- metrics 9100 --> PR[Prometheus]
```

## 2. Tầm nhìn nào bị che theo container

| Thứ đọc | Bị che? | Cờ để vá |
|---|---|---|
| `/proc/meminfo`, `/proc/stat`, `/proc/loadavg` | Không, luôn là của cả máy | không cần |
| Card mạng, `/proc/net` | Có (network namespace) | `hostNetwork: true` |
| Danh sách tiến trình | Có (PID namespace) | `hostPID: true` |
| Bảng mount, `df` | Có (mount namespace) | mount `/host/root` |

Lưu ý với cấu hình hiện tại: `hostPID` gần như không đổi metric nào. `node_procs_running` và `node_procs_blocked` đọc từ `/proc/stat` (toàn máy, không bị che), còn collector `processes` đếm theo tiến trình đang tắt mặc định (không có metric `node_processes_*`). Chart bật `hostPID` sẵn để dùng khi bật collector đó.

Kiểm trên dev box:
```bash
head -1 /proc/meminfo; docker run --rm alpine head -1 /proc/meminfo     # giống nhau
ls /sys/class/net;     docker run --rm alpine ls /sys/class/net         # khác nhau
docker run --rm --net=host --pid=host alpine ls /sys/class/net          # giống lại
```

## 3. Lọc filesystem: từ mọi mount đến ổ thật

```mermaid
flowchart TD
  A[Mọi mount của node] --> B[Loại theo kiểu fs]
  B --> C[Loại theo đường dẫn mount]
  C --> D[Ổ thật và tmpfs của run]
  B -. loại .-> X1[proc sysfs cgroup]
  B -. loại .-> X2[squashfs luôn đầy 100%]
  B -. loại .-> X3[overlay của container]
  C -. loại .-> X4[var lib kubelet và containerd]
```

Cụm này sau lọc: `ext4` 4, `tmpfs` 4, `vfat` 2 (ổ thật cộng `/run`, `/run/lock`, `/boot/efi` ở hai node). Truy vấn:
```
count by (fstype) (node_filesystem_size_bytes)
```

## 4. Bốn thành phần tự mở metrics: kubelet, cAdvisor, API server, CoreDNS

Khác node-exporter hay kube-state-metrics, bốn thứ này **không cần ai dựng exporter**: chương trình tự phục vụ `/metrics`. Việc chart làm chỉ là chỉ cho Prometheus cách tìm chúng.

### 4.1 Chúng chạy ở đâu

```mermaid
flowchart TD
  subgraph S[Node rke2-server]
    KL1[kubelet tiến trình cổng 10250]
    API[kube-apiserver static pod cổng 6443]
    ET[etcd static pod]
    CD1[CoreDNS Pod cổng 9153]
  end
  subgraph W[Node deliver-instance]
    KL2[kubelet tiến trình cổng 10250]
    CD2[CoreDNS Pod cổng 9153]
  end
  KL1 -- đọc file manifest, chạy --> API
  KL1 -- đọc file manifest, chạy --> ET
```

| Thành phần | Dạng | Ai chạy nó |
|---|---|---|
| kubelet | tiến trình trên mỗi node | RKE2 khởi động |
| API server | static pod, chỉ trên node control plane | kubelet đọc file manifest trên đĩa và dựng, nên chạy được cả khi API server chưa có |
| CoreDNS | Pod thường (Deployment, 2 bản) | Kubernetes |
| cAdvisor | không phải chương trình riêng | nằm trong kubelet |

### 4.2 Bên trong kubelet: một cổng, ba đường dẫn

```mermaid
flowchart LR
  subgraph KL[kubelet mỗi node cổng 10250]
    M1[metrics của kubelet]
    M2[cAdvisor]
    M3[prober]
  end
  CG[cgroup của kernel] --> M2
  CT[containerd] --> M1
  PB[kết quả liveness readiness] --> M3
  M1 -- /metrics --> PR[Prometheus]
  M2 -- /metrics/cadvisor --> PR
  M3 -- /metrics/probes --> PR
```

| Đường dẫn | Nội dung | Ví dụ |
|---|---|---|
| `/metrics` | kubelet tự đo mình | `kubelet_running_pods` |
| `/metrics/cadvisor` | CPU, RAM, mạng, đĩa của **từng container** (cAdvisor đọc cgroup) | `container_cpu_usage_seconds_total` |
| `/metrics/probes` | kết quả kiểm tra liveness và readiness | `prober_probe_total` |

Cùng một cổng, ba nội dung khác nhau, nên ServiceMonitor `kps-kubelet` có 3 `endpoints`, tức 3 pool (`kps-kubelet/0|1|2`), nhân hai node là 6 target.

### 4.3 Prometheus tìm chúng bằng cách nào

```mermaid
flowchart LR
  SMK[ServiceMonitor kps-kubelet] --> SK[Service kps-kubelet kube-system]
  SMA[ServiceMonitor kps-apiserver] --> SA[Service kubernetes default]
  SMC[ServiceMonitor kps-coredns] --> SC[Service kps-coredns kube-system]
  SK --> EK[Địa chỉ 2 node cổng 10250]
  SA --> EA[Địa chỉ control plane cổng 6443]
  SC --> EC[2 Pod CoreDNS cổng 9153]
  OP[Operator] -- tự ghi địa chỉ --> EK
```

| Service | Ai tạo | Địa chỉ phía sau đến từ đâu |
|---|---|---|
| `kps-kubelet` | **Operator** (cờ `--kubelet-service`), nhãn `managed-by=prometheus-operator` | không có `selector` vì kubelet không phải Pod, Operator liệt kê các Node rồi tự ghi địa chỉ |
| `kubernetes` (ns default) | Kubernetes tạo sẵn, ai cũng có | API server tự đăng ký địa chỉ của nó |
| `kps-coredns` | **chart Helm** | có `selector: k8s-app=kube-dns`, trỏ vào 2 Pod CoreDNS. Cần Service riêng vì Service gốc `rke2-coredns` chỉ mở cổng 53, không có 9153 |

Điểm chung: cả ba **đều đi qua Service chỉ để dò địa chỉ**, rồi Prometheus scrape từng địa chỉ riêng lẻ.

