# Multus + Cilium Dual-Network Topology (`preprod-multus`)

Hands-on Kubernetes multi-interface lab environment combining **Cilium** (primary CNI) with **Multus** (meta-CNI) and an external **`service-host`** on an isolated secondary L2 subnet (`192.168.58.0/24`), aligned with the **CKNE / LFS2015 Chapter 6 (*Multi-Interface Pods with Multus*)** curriculum.

---

## 1. Context & Architecture

By default, Kubernetes assigns every pod a single `eth0` interface on the primary cluster pod network (`10.1.0.0/16` managed by Cilium). Workloads such as storage gateways, network functions (NFV), or multi-tenant services often require a **second CNI-managed interface** connected to a physically or logically separate network.

In this topology:

1. **Cilium (`eth0`)** remains the primary CNI, handling cluster pod-to-pod traffic, Services, CoreDNS, Gateway API, and default routing.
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
| `service-host` | `service-host` | `192.168.56.30` | `192.168.58.30` | External Ubuntu VM running `nginx` on `192.168.58.30:80` |

### Subnets

- **`main` (`errbr-56`, `192.168.56.0/24`)**: Management SSH, Ansible, Kubernetes API (`192.168.56.10:6443`), and Cilium primary pod overlay (`10.1.0.0/16`).
- **`service` (`errbr-58`, `192.168.58.0/24`)**: Dedicated secondary L2 bridge for Multus secondary attachments (`macvlan`, `ipvlan`, `bridge`). `service-host` listens on `192.168.58.30:80` and echoes the caller's source IP (`client_ip=$remote_addr`) so you can prove traffic traverses `data0` instead of `eth0`.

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

# Confirm Multus Thick DaemonSet is Ready on both cluster nodes
kubectl --context=k8s-homelab-preprod-multus -n kube-system rollout status ds/kube-multus-ds

# Confirm 00-multus.conf and delegate binaries on kube-worker-1
errant ssh kube-worker-1 -- "sudo ls -la /etc/cni/net.d/ && ls /opt/cni/bin/"
```

---

## 4. Hands-On Exercises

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

# 4. Call service-host over the secondary network
kubectl --context=k8s-homelab-preprod-multus exec multus-client -- curl -s http://192.168.58.30
# Expect: service-host=service-host server_ip=192.168.58.30 client_ip=192.168.58.100 uri=/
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

# 3. Confirm connectivity to service-host over data0
kubectl exec multus-chained -- curl -s http://192.168.58.30
```

### Exercise 3: Troubleshooting Drills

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
kubectl --context=k8s-homelab-preprod-multus delete pod multus-client multus-chained multus-missing-nad multus-missing-master multus-hijack-route --ignore-not-found
kubectl --context=k8s-homelab-preprod-multus delete net-attach-def service-net service-net-chained broken-master-net --ignore-not-found
```
