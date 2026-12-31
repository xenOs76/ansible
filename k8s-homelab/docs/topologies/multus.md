# Multus + Cilium Dual-Network Topology (`preprod-multus`)

Hands-on Kubernetes multi-interface lab environment combining **Cilium** (primary CNI) with **Multus** (meta-CNI) and an external **`service-host`** on an isolated secondary L2 subnet (`192.168.58.0/24`), aligned with the **CKNE / LFS2015 Chapter 6 (*Multi-Interface Pods with Multus*)** curriculum.

## Table of Contents

- [1. Context & Architecture](#1-context--architecture)
- [2. Infrastructure & VM Inventory](#2-infrastructure--vm-inventory)
  - [Subnets](#subnets)
- [3. Deploying & Verifying the Topology](#3-deploying--verifying-the-topology)
  - [Baseline Health Checks](#baseline-health-checks)
- [4. Hands-On Exercises](#4-hands-on-exercises)
  - [CNI Chaining vs. Multus Delegation (LFS2015 Ch. 6)](#cni-chaining-vs-multus-delegation-lfs2015-ch-6)
  - [Exercise 1: Attach a Secondary `macvlan` Interface & Reach `service-host`](#exercise-1-attach-a-secondary-macvlan-interface--reach-service-host)
  - [Exercise 2: CNI Chaining (`macvlan` + `tuning`) vs. Delegation](#exercise-2-cni-chaining-macvlan--tuning-vs-delegation)
  - [Exercise 3: Bandwidth-Limited Storage Network (`bridge` + `bandwidth` Chain & `iperf3`)](#exercise-3-bandwidth-limited-storage-network-bridge--bandwidth-chain--iperf3)
  - [Exercise 4: Troubleshooting Drills](#exercise-4-troubleshooting-drills)
- [5. References & Study Material](#5-references--study-material)

---

## 1. Context & Architecture

By default, Kubernetes assigns every pod a single `eth0` interface on the primary cluster pod network (`10.1.0.0/16` managed by Cilium). Workloads such as storage gateways, network functions (NFV), or multi-tenant services often require a **second CNI-managed interface** connected to a physically or logically separate network.

In this topology:

1. **Cilium (`eth0`) & L2 LoadBalancer (`192.168.56.200`)**: Cilium remains the primary CNI, handling cluster pod-to-pod traffic, Services, CoreDNS, Gateway API (`shared-gateway` at `192.168.56.200:80/443` / `lb.k8s-pre.os76.xyz` via `CiliumL2AnnouncementPolicy` on `ens3`), `cert-manager` TLS (`*.k8s-pre.os76.xyz`), and default routing.
1. **Non-exclusive CNI mode (`cni.exclusive=false`)**: Cilium is configured via `cilium_cni_exclusive: false` in [group_vars/preprod_multus.yml](../../group_vars/preprod_multus.yml) so `cilium-agent` does not delete or overwrite `/etc/cni/net.d/00-multus.conf`.
1. **Multus Thick Plugin (`roles/multus`)**: Deployed as `daemonset/kube-multus-ds` (`v4.2.4`) in `kube-system` **after** Cilium is Ready. The container runtime (`containerd`) invokes `00-multus.conf` first; Multus delegates `eth0` to Cilium and any requested secondary interfaces (`net1`, `data0`, ...) to reference CNI plugins in `/opt/cni/bin` (`bridge`, `macvlan`, `ipvlan`, `host-local`, `bandwidth`, `tuning`).
1. **Minimal by design**: `roles/multus` intentionally installs only the Multus meta-CNI and verifies delegate binaries—creating `NetworkAttachmentDefinition` resources is left to you as hands-on exercises.

![Multus Dual-Network Topology Architecture](../images/multus-topology-architecture.jpg)

---

## 2. Infrastructure & VM Inventory

Defined in [Errantfile.yaml](../../Errantfile.yaml) (`topologies.multus`) and [inventory/preprod-multus/hosts.ini](../../inventory/preprod-multus/hosts.ini):

| Node Name | Profile | `main` IP (`errbr-56`) | `service` IP (`errbr-58`) | Role |
| :--- | :--- | :--- | :--- | :--- |
| `kube-control-plane` | `control-plane` | `192.168.56.10` | `192.168.58.10` | Control Plane, API Server, etcd, Cilium, Multus DS |
| `kube-worker-1` | `worker` (4 GB RAM) | `192.168.56.21` | `192.168.58.21` | Worker Node running multi-interface Pods |
| `service-host` | `service-host` | `192.168.56.30` | `192.168.58.30` | External Ubuntu VM running `go-httpbin` (`:80`) and `iperf3` (`:5201`) |

### Subnets

- **`main` (`errbr-56`, `192.168.56.0/24`)**: Management SSH, Ansible, Kubernetes API (`192.168.56.10:6443`), Cilium primary pod overlay (`10.1.0.0/16`), and Cilium L2 LoadBalancer VIP (`192.168.56.200` / `lb.k8s-pre.os76.xyz` announced on `kube-worker-1` `ens3`).
- **`service` (`errbr-58`, `192.168.58.0/24`)**: Dedicated secondary L2 bridge for Multus secondary attachments
  (`macvlan`, `ipvlan`, `bridge`). `service-host` listens on `192.168.58.30:80` (`go-httpbin`, e.g. `/ip` and `/get`)
  and `192.168.58.30:5201` (`iperf3 -s`) so you can prove both routing path and throughput limits over `data0`.

---

## 3. Deploying & Verifying the Topology

```bash
cd k8s-homelab

# 1. Boot the 3 Errant VMs and configure inter-node SSH
make preprod-multus-up

# 2. Deploy Kubernetes, Cilium (cni.exclusive=false), Multus, and service-host
make preprod-multus-deploy

# 3. Sync kubeconfig to your workstation (context: k8s-homelab-preprod-multus)
make preprod-multus-sync-kubeconfig
```

### Baseline Health Checks

```bash
# Confirm Cilium is healthy and non-exclusive
kubectl --context=k8s-homelab-preprod-multus -n kube-system get cm cilium-config -o jsonpath='{.data.cni-exclusive}{"\n"}'
# Expected: false

# Confirm Cilium L2 LoadBalancer VIP (192.168.56.200) & Gateway TLS (*.k8s-pre.os76.xyz)
kubectl --context=k8s-homelab-preprod-multus -n kube-public get gateway shared-gateway
kubectl --context=k8s-homelab-preprod-multus -n kube-system get lease | grep l2announce
curl -vk https://lb.k8s-pre.os76.xyz

# Confirm Multus Thick DaemonSet is Ready on both cluster nodes
kubectl --context=k8s-homelab-preprod-multus -n kube-system rollout status ds/kube-multus-ds

# Confirm 00-multus.conf and delegate binaries on kube-worker-1
errant ssh kube-worker-1 -- "sudo ls -la /etc/cni/net.d/ && ls /opt/cni/bin/"
```

---

## 4. Hands-On Exercises

### CNI Chaining vs. Multus Delegation (LFS2015 Ch. 6)

Two CNI composition mechanisms are easy to confuse because both involve multiple plugins:

- **CNI Chaining (`.conflist` `plugins` array)**: Calls plugins sequentially for the *same* network attachment,
  passing `prevResult` forward (and tearing down in reverse order). Chained plugins (`bandwidth`, `tuning`,
  `portmap`, `firewall`) add capabilities to an existing interface without adding another interface.
- **Multus Delegation (`NetworkAttachmentDefinition`)**: Invokes a plugin—or an entire CNI chain—once *per* requested
  network attachment, producing separate interfaces (`eth0`, `data0`, ...).

| Dimension | CNI Chaining | Multus Delegation |
| :--- | :--- | :--- |
| **Configuration** | `plugins` array (`.conflist`) | `NetworkAttachmentDefinition` + pod annotation |
| **Execution** | Sequential on one attachment (`prevResult`) | Independent call per attachment |
| **Pod Result** | Adds capabilities to an existing interface | Adds separate interfaces (`eth0`, `data0`) |
| **Typical Use** | Rate limiting (`bandwidth`), sysctls (`tuning`) | Connecting to distinct physical/logical networks |

> **Design rule:** If a workload only needs rate limiting or a `sysctl` change on its existing interface, use CNI
> chaining. Use Multus delegation when the workload needs to attach to a separate network, and combine both when a
> secondary network attachment also needs chained capabilities (Exercises 2 and 3).

### Exercise 1: Attach a Secondary `macvlan` Interface & Reach `service-host`

First, discover the interface name bound to `192.168.58.21` on `kube-worker-1` (typically `ens4` or `enp2s0`):

```bash
errant ssh kube-worker-1 -- "ip -o -4 addr show | grep 192.168.58."
```

Create a `NetworkAttachmentDefinition` using `macvlan` with that interface as `master` (replace `ens4` if your guest uses a different name), save it as `service-net.yaml`, and apply it:

```yaml
apiVersion: k8s.cni.cncf.io/v1
kind: NetworkAttachmentDefinition
metadata:
  name: service-net
  namespace: default
spec:
  config: '{
    "cniVersion": "1.0.0",
    "type": "macvlan",
    "master": "ens4",
    "mode": "bridge",
    "ipam": {
      "type": "host-local",
      "subnet": "192.168.58.0/24",
      "rangeStart": "192.168.58.100",
      "rangeEnd": "192.168.58.150"
    }
  }'
```

```bash
kubectl --context=k8s-homelab-preprod-multus apply -f service-net.yaml
```

Deploy a pod requesting `service-net` as `data0` (pinned to `kube-worker-1`), save it as `multus-client.yaml`, and apply it:

```yaml
apiVersion: v1
kind: Pod
metadata:
  name: multus-client
  annotations:
    k8s.v1.cni.cncf.io/networks: '[{"name": "service-net", "interface": "data0"}]'
spec:
  nodeName: kube-worker-1
  containers:
    - name: netdrill
      image: ghcr.io/xenos76/netdrill:latest
      command: ["sleep", "infinity"]
```

```bash
kubectl --context=k8s-homelab-preprod-multus apply -f multus-client.yaml
```

Verify both interfaces, routing, Multus status, and direct L2 connectivity to `service-host`:

```bash
# 1. Check both interfaces exist inside the pod
kubectl --context=k8s-homelab-preprod-multus exec multus-client -- ip -o -4 address
# Expect: eth0 (10.1.x.x) and data0 (192.168.58.100)

# 2. Check routing table (default route stays on eth0; 192.168.58.0/24 uses data0)
kubectl --context=k8s-homelab-preprod-multus exec multus-client -- ip route

# 3. Inspect Multus network-status annotation
kubectl --context=k8s-homelab-preprod-multus get pod multus-client -o jsonpath='{.metadata.annotations.k8s\.v1\.cni\.cncf\.io/network-status}' | jq .

# 4. Call service-host go-httpbin over the secondary network
kubectl --context=k8s-homelab-preprod-multus exec multus-client -- curl -s http://192.168.58.30/ip
# Expect: {"origin":"192.168.58.100"}
```

### Exercise 2: CNI Chaining (`macvlan` + `tuning`) vs. Delegation

To combine **Multus delegation** with **CNI chaining**, use a `.conflist`-style `plugins` array inside `NetworkAttachmentDefinition.spec.config` (for example, `macvlan` followed by `tuning` to customize interface settings such as MTU or `sysctl`s — note that the `bandwidth` plugin requires a `veth`-backed plugin like `bridge` and will fail on `macvlan`). You do **not** need to delete `service-net`: `service-net-chained` uses a separate name and a non-overlapping IPAM range (`192.168.58.151`–`192.168.58.200`), so both can coexist:

```yaml
apiVersion: k8s.cni.cncf.io/v1
kind: NetworkAttachmentDefinition
metadata:
  name: service-net-chained
  namespace: default
spec:
  config: '{
    "cniVersion": "1.0.0",
    "name": "service-net-chained",
    "plugins": [
      {
        "type": "macvlan",
        "master": "ens4",
        "mode": "bridge",
        "ipam": {
          "type": "host-local",
          "subnet": "192.168.58.0/24",
          "rangeStart": "192.168.58.151",
          "rangeEnd": "192.168.58.200"
        }
      },
      {
        "type": "tuning",
        "mtu": 1400
      }
    ]
  }'
```

```bash
kubectl --context=k8s-homelab-preprod-multus apply -f service-net-chained.yaml
```

Deploy a second pod (`multus-chained.yaml`) attached to `service-net-chained` and verify both `service-host` connectivity and the custom MTU (`1400`) applied by the chained `tuning` plugin:

```yaml
apiVersion: v1
kind: Pod
metadata:
  name: multus-chained
  annotations:
    k8s.v1.cni.cncf.io/networks: '[{"name": "service-net-chained", "interface": "data0"}]'
spec:
  nodeName: kube-worker-1
  containers:
    - name: netdrill
      image: ghcr.io/xenos76/netdrill:latest
      command: ["sleep", "infinity"]
```

```bash
kubectl --context=k8s-homelab-preprod-multus apply -f multus-chained.yaml

# 1. Confirm data0 received an IP from the chained pool (192.168.58.151-200)
kubectl exec multus-chained -- ip -o -4 address

# 2. Confirm the chained tuning plugin set mtu 1400 on data0
kubectl exec multus-chained -- ip link show data0

# 3. Confirm connectivity to service-host go-httpbin over data0
kubectl exec multus-chained -- curl -s http://192.168.58.30/ip
```

### Exercise 3: Bandwidth-Limited Storage Network (`bridge` + `bandwidth` Chain & `iperf3`)

Simulate a rate-limited storage network attachment by combining **Multus delegation** (a secondary `data0` interface)
with **CNI chaining** (`bridge` followed by `bandwidth`).

> **Why `bridge` instead of `macvlan`?** The CNI `bandwidth` plugin applies Linux `tc` (Token Bucket Filter and
> `ingress` qdisc) to the host-side `veth` interface (`hostInterface` in `prevResult`). It requires a `veth`-backed
> plugin such as `bridge` or `ptp` and will fail on `macvlan`.

First, measure the **unthrottled baseline** from an ephemeral pod on `kube-worker-1` against `iperf3-server` on
`service-host` (`192.168.58.30:5201`):

```bash
# Baseline egress (pod -> service-host) and ingress (-R, service-host -> pod)
kubectl --context=k8s-homelab-preprod-multus run iperf-baseline --rm -it --restart=Never \
  --image=ghcr.io/xenos76/netdrill:latest \
  --overrides='{"spec":{"nodeName":"kube-worker-1"}}' \
  -- sh -c 'iperf3 -c 192.168.58.30 -t 5 && iperf3 -c 192.168.58.30 -R -t 5'
```

Next, create a `NetworkAttachmentDefinition` (`storage-net-limited.yaml`) using `bridge` (`stor0`) with
`isGateway: true` and `ipMasq: true` on a dedicated routed storage CIDR (`192.168.59.0/24`) so it does not overlap
with `ens4` (`192.168.58.21/24`), and chain the `bandwidth` plugin capped at **1 Mbps** (`1000000` bits/sec):

```yaml
apiVersion: k8s.cni.cncf.io/v1
kind: NetworkAttachmentDefinition
metadata:
  name: storage-net-limited
  namespace: default
spec:
  config: '{
    "cniVersion": "1.0.0",
    "name": "storage-net-limited",
    "plugins": [
      {
        "type": "bridge",
        "bridge": "stor0",
        "isGateway": true,
        "ipMasq": true,
        "ipam": {
          "type": "host-local",
          "subnet": "192.168.59.0/24",
          "rangeStart": "192.168.59.10",
          "rangeEnd": "192.168.59.50",
          "routes": [
            { "dst": "192.168.58.0/24" }
          ]
        }
      },
      {
        "type": "bandwidth",
        "ingressRate": 1000000,
        "ingressBurst": 200000,
        "egressRate": 1000000,
        "egressBurst": 200000
      }
    ]
  }'
```

```bash
kubectl --context=k8s-homelab-preprod-multus apply -f storage-net-limited.yaml
```

Deploy a pod (`storage-client.yaml`) attached to `storage-net-limited` as `data0`:

```yaml
apiVersion: v1
kind: Pod
metadata:
  name: storage-client
  annotations:
    k8s.v1.cni.cncf.io/networks: '[{"name": "storage-net-limited", "interface": "data0"}]'
spec:
  nodeName: kube-worker-1
  containers:
    - name: netdrill
      image: ghcr.io/xenos76/netdrill:latest
      command: ["sleep", "infinity"]
```

```bash
kubectl --context=k8s-homelab-preprod-multus apply -f storage-client.yaml
```

Verify routing, source NAT via `stor0`, the ~1 Mbps rate limit in both directions with `iperf3`, and the kernel `tc`
qdiscs on `kube-worker-1`:

```bash
# 1. Confirm data0 has 192.168.59.10 and routes 192.168.58.0/24 via data0 (default stays on eth0)
kubectl --context=k8s-homelab-preprod-multus exec storage-client -- ip -o -4 address
kubectl --context=k8s-homelab-preprod-multus exec storage-client -- ip route

# 2. Confirm connectivity via ipMasq (service-host sees kube-worker-1's 192.168.58.21)
kubectl --context=k8s-homelab-preprod-multus exec storage-client -- curl -s http://192.168.58.30/ip

# 3. Measure egress and ingress throughput (expect ~0.9-1.0 Mbits/sec)
kubectl --context=k8s-homelab-preprod-multus exec storage-client -- iperf3 -c 192.168.58.30 -t 5
kubectl --context=k8s-homelab-preprod-multus exec storage-client -- iperf3 -c 192.168.58.30 -R -t 5

# 4. Inspect the tc tbf/ingress shaping qdiscs created by the bandwidth plugin on kube-worker-1
errant ssh kube-worker-1 -- "tc qdisc show | grep -E 'tbf|ingress'"
```

### Exercise 4: Troubleshooting Drills

#### Drill A: Missing `NetworkAttachmentDefinition`

```bash
kubectl --context=k8s-homelab-preprod-multus apply -f - <<'EOF'
apiVersion: v1
kind: Pod
metadata:
  name: multus-missing-nad
  annotations:
    k8s.v1.cni.cncf.io/networks: wrong-net
spec:
  nodeName: kube-worker-1
  containers:
    - name: netdrill
      image: ghcr.io/xenos76/netdrill:latest
      command: ["sleep", "infinity"]
EOF

kubectl --context=k8s-homelab-preprod-multus describe pod multus-missing-nad | grep -A 5 Events:
# Expect: FailedCreatePodSandBox ... cannot find a network-attachment-definition (wrong-net) in namespace (default)
```

#### Drill B: Missing `master` Interface (`Link not found`)

```bash
kubectl --context=k8s-homelab-preprod-multus apply -f - <<'EOF'
apiVersion: k8s.cni.cncf.io/v1
kind: NetworkAttachmentDefinition
metadata:
  name: broken-master-net
  namespace: default
spec:
  config: '{
    "cniVersion": "1.0.0",
    "type": "macvlan",
    "master": "eth99",
    "mode": "bridge",
    "ipam": {
      "type": "host-local",
      "subnet": "192.168.58.0/24",
      "rangeStart": "192.168.58.210",
      "rangeEnd": "192.168.58.220"
    }
  }'
---
apiVersion: v1
kind: Pod
metadata:
  name: multus-missing-master
  annotations:
    k8s.v1.cni.cncf.io/networks: broken-master-net
spec:
  nodeName: kube-worker-1
  containers:
    - name: netdrill
      image: ghcr.io/xenos76/netdrill:latest
      command: ["sleep", "infinity"]
EOF

kubectl --context=k8s-homelab-preprod-multus describe pod multus-missing-master | grep -A 5 Events:
# Expect: FailedCreatePodSandBox ... "eth99": Link not found
```

#### Drill C: Default Route Hijack (`default-route` moved off `eth0`)

```bash
kubectl --context=k8s-homelab-preprod-multus apply -f - <<'EOF'
apiVersion: v1
kind: Pod
metadata:
  name: multus-hijack-route
  annotations:
    k8s.v1.cni.cncf.io/networks: '[{"name": "service-net", "interface": "data0", "default-route": ["192.168.58.1"]}]'
spec:
  nodeName: kube-worker-1
  containers:
    - name: netdrill
      image: ghcr.io/xenos76/netdrill:latest
      command: ["sleep", "infinity"]
EOF

# Observe that default via 192.168.58.1 now points to data0 instead of eth0
kubectl --context=k8s-homelab-preprod-multus exec multus-hijack-route -- ip route

# Observe cluster DNS / external traffic failing via data0
kubectl --context=k8s-homelab-preprod-multus exec multus-hijack-route -- nslookup kubernetes.default || true
```

#### Cleanup

```bash
kubectl --context=k8s-homelab-preprod-multus delete pod multus-client multus-chained storage-client multus-missing-nad multus-missing-master multus-hijack-route --ignore-not-found
kubectl --context=k8s-homelab-preprod-multus delete net-attach-def service-net service-net-chained storage-net-limited broken-master-net --ignore-not-found
```

---

## 5. References & Study Material

- **Multus CNI (Meta-CNI & `NetworkAttachmentDefinition` usage)**:
  - [Multus Quickstart Guide](https://github.com/k8snetworkplumbingwg/multus-cni/blob/master/docs/quickstart.md) — Thick/thin plugin installation and `/etc/cni/net.d/00-multus.conf` overview
  - [Multus How-To-Use Guide](https://github.com/k8snetworkplumbingwg/multus-cni/blob/master/docs/how-to-use.md) — Manual `NetworkAttachmentDefinition` authoring, pod annotations (`k8s.v1.cni.cncf.io/networks`), and custom routing
  - [Kubernetes Network Plumbing Working Group Multi-Network Spec](https://github.com/k8snetworkplumbingwg/multi-net-spec) — Standard CRD and annotation specification
- **CNI Specification & Reference Plugins (`/opt/cni/bin`)**:
  - [CNI Specification (`cni.dev`)](https://www.cni.dev/docs/spec/) — How `.conf` / `.conflist` files, `ADD`/`DEL`/`CHECK`, `prevResult` chaining, and IPAM delegation work
  - [Official CNI Reference & Meta Plugins (`cni.dev`)](https://www.cni.dev/plugins/current/) — Per-plugin configuration guides for `bridge`, `macvlan`, `ipvlan`, `host-local`, `tuning`, and `bandwidth`
  - [Kubernetes Network Plugins Concept Docs](https://kubernetes.io/docs/concepts/extend-kubernetes/compute-storage-net/network-plugins/) — How `kubelet` / `containerd` invokes CNI plugins
- **Cilium & Test Host Tooling**:
  - [Cilium Role (`roles/cilium`)](../../roles/cilium/tasks/main.yml) — Configures `cni.exclusive=false` in `cilium-config` so Cilium does not overwrite `00-multus.conf`
  - [`go-httpbin`](https://github.com/mccutchen/go-httpbin) — HTTP request-inspection server running on `service-host:80`
  - [`iperf3`](https://software.es.net/iperf/) — Network throughput measurement tool running on `service-host:5201`
- **CKNE Study Material (`llm-wiki`)**:
  - `raw/programming/kubernetes/lfs2015/06-multi-interface-pods-with-multus.md` — LFS2015 Chapter 6 (*Multi-Interface Pods with Multus*): delegation vs. chaining, `host-local` multi-node caveats, and inside-out troubleshooting
