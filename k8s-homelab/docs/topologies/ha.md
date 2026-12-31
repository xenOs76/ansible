# High Availability Topology (`preprod-ha`)

Three-control-plane, single-worker Kubernetes cluster fronted by a **Keepalived VRRP Virtual IP (`192.168.56.9:8443`)** and **HAProxy** load balancer (`roles/ha_control_plane`), designed for HA control-plane failover, stacked `etcd` quorum, and multi-master upgrade drills.

## Table of Contents

- [1. Context & Architecture](#1-context--architecture)
- [2. Infrastructure & VM Inventory](#2-infrastructure--vm-inventory)
  - [Network & VIPs](#network--vips)
- [3. Deploying & Verifying the Topology](#3-deploying--verifying-the-topology)
  - [Baseline Health Checks](#baseline-health-checks)
- [4. Hands-On Verification Exercises](#4-hands-on-verification-exercises)
  - [Exercise 1: Control-Plane VIP Failover](#exercise-1-control-plane-vip-failover)

---

## 1. Context & Architecture

In a single-master cluster, losing the control plane makes the Kubernetes API unreachable. The `ha` topology eliminates that single point of failure:

1. **Keepalived VRRP VIP (`192.168.56.9`)**: `kube-cp-1`, `kube-cp-2`, and `kube-cp-3` participate in a VRRP group; one node holds `192.168.56.9` as `MASTER` while the others act as `BACKUP`.
1. **HAProxy Load Balancer (`:8443`)**: Runs on all three control-plane nodes, listening on `192.168.56.9:8443` and health-checking local/peer `kube-apiserver` instances (`:6443`), with Prometheus metrics exposed on `:8405`.
1. **Stacked `etcd` Quorum**: Each control-plane node runs a stacked `etcd` member (`3` members = tolerates `1` node failure).
1. **Worker Node (`kube-worker-1`)**: Joins against the API VIP (`192.168.56.9:8443`) and runs Cilium eBPF + L2 Announcements (`192.168.56.200:80/443` for `shared-gateway` / `lb.k8s-pre.os76.xyz`) with `cert-manager` TLS (`*.k8s-pre.os76.xyz`).

![HA Topology Architecture](../images/ha-topology-architecture.jpg)

---

## 2. Infrastructure & VM Inventory

Defined in [Errantfile.yaml](../../Errantfile.yaml) (`topologies.ha`), [inventory/preprod-ha/hosts.ini](../../inventory/preprod-ha/hosts.ini), and [group_vars/preprod_ha.yml](../../group_vars/preprod_ha.yml):

| Node Name | Profile | IP (`errbr-56`) | Resources | Role |
| :--- | :--- | :--- | :--- | :--- |
| `kube-cp-1` | `control-plane` | `192.168.56.10` | 2 vCPU, 2.5 GB RAM, 25 GB root + 20 GB `/dev/vdb` | Control Plane 1, HAProxy + Keepalived, stacked etcd |
| `kube-cp-2` | `control-plane` | `192.168.56.11` | 2 vCPU, 2.5 GB RAM, 25 GB root | Control Plane 2, HAProxy + Keepalived, stacked etcd |
| `kube-cp-3` | `control-plane` | `192.168.56.12` | 2 vCPU, 2.5 GB RAM, 25 GB root | Control Plane 3, HAProxy + Keepalived, stacked etcd |
| `kube-worker-1` | `worker` | `192.168.56.21` | 2 vCPU, 2 GB RAM, 25 GB root | Worker Node |

### Network & VIPs

- **`main` (`errbr-56`, `192.168.56.0/24`)**: Management SSH, Kubernetes API VIP (`192.168.56.9:8443`), HAProxy metrics (`:8405`), and Cilium Pod CIDR (`10.1.0.0/16`).
- **Cilium L2 LoadBalancer (`192.168.56.200/29`)**: `CiliumLoadBalancerIPPool/homelab-lb-pool` + `CiliumL2AnnouncementPolicy/homelab-l2-policy` (`^eth1$`, `^ens3$`) expose `Gateway/shared-gateway` (`kube-public`) at `192.168.56.200:80/443` (`lb.k8s-pre.os76.xyz`).

---

## 3. Deploying & Verifying the Topology

```bash
cd k8s-homelab

# 1. Boot VMs, configure inter-node SSH, and deploy HAProxy + Keepalived
make preprod-ha-up

# 2. Deploy 3-master Kubernetes cluster and Cilium CNI
make preprod-ha-deploy

# 3. Sync kubeconfig to your workstation (context: k8s-homelab-preprod-ha)
make preprod-ha-sync-kubeconfig
```

### Baseline Health Checks

```bash
# Confirm all 4 nodes (3 control-plane + 1 worker) are Ready
kubectl --context=k8s-homelab-preprod-ha get nodes -o wide

# Verify kubeconfig targets the HA VIP (192.168.56.9:8443)
kubectl --context=k8s-homelab-preprod-ha cluster-info

# Verify Cilium L2 LoadBalancer VIP (192.168.56.200) & Gateway
kubectl --context=k8s-homelab-preprod-ha -n kube-public get gateway shared-gateway
kubectl --context=k8s-homelab-preprod-ha -n kube-system get lease | grep l2announce

# Verify stacked etcd 3-member quorum on kube-cp-1
errant ssh kube-cp-1 -- "sudo ETCDCTL_API=3 etcdctl \
  --endpoints=https://192.168.56.10:2379,https://192.168.56.11:2379,https://192.168.56.12:2379 \
  --cacert=/etc/kubernetes/pki/etcd/ca.crt \
  --cert=/etc/kubernetes/pki/etcd/server.crt \
  --key=/etc/kubernetes/pki/etcd/server.key endpoint status -w table"
```

---

## 4. Hands-On Verification Exercises

### Exercise 1: Control-Plane VIP Failover

Identify which node currently holds the `192.168.56.9` VIP, stop `keepalived` (or `kube-apiserver`) on that node, and verify `kubectl --context=k8s-homelab-preprod-ha get nodes` continues to succeed via a backup control-plane node:

```bash
# Find current VIP holder
VIP_HOLDER=""
for n in kube-cp-1 kube-cp-2 kube-cp-3; do
  echo "=== $n ==="
  if errant ssh "$n" -- "ip -4 addr show | grep -q 192.168.56.9"; then
    echo "VIP holder: $n"
    VIP_HOLDER="$n"
  fi
done

# Simulate Keepalived failover on the detected VIP holder
errant ssh "$VIP_HOLDER" -- "sudo systemctl stop keepalived"
kubectl --context=k8s-homelab-preprod-ha get nodes

# Verify another node acquired the VIP
for n in kube-cp-1 kube-cp-2 kube-cp-3; do
  [ "$n" = "$VIP_HOLDER" ] && continue
  errant ssh "$n" -- "ip -4 addr show | grep 192.168.56.9 && echo 'New VIP holder: $n' || true"
done

errant ssh "$VIP_HOLDER" -- "sudo systemctl start keepalived"
```
