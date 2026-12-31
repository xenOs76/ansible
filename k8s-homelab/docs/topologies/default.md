# Default Topology (`preprod`)

Standard single-control-plane, dual-worker Kubernetes cluster on a single private Libvirt bridge (`errbr-56`), used as the primary environment for general homelab workloads, storage subsystems, CKA/CKS labs, and rolling upgrades.

## Table of Contents

- [1. Context & Architecture](#1-context--architecture)
- [2. Infrastructure & VM Inventory](#2-infrastructure--vm-inventory)
  - [Network & Cilium L2 LoadBalancer](#network--cilium-l2-loadbalancer)
- [3. Deploying & Verifying the Topology](#3-deploying--verifying-the-topology)
  - [Baseline Health Checks](#baseline-health-checks)
- [4. Hands-On Verification Exercises](#4-hands-on-verification-exercises)
  - [Exercise 1: Cross-Node Pod-to-Pod Connectivity](#exercise-1-cross-node-pod-to-pod-connectivity)
  - [Exercise 2: Snapshot & Revert Practice](#exercise-2-snapshot--revert-practice)

---

## 1. Context & Architecture

The `default` topology mirrors a classic 3-node cluster:

1. **Single Control Plane (`kube-control-plane`)**: Runs `kube-apiserver` (`:6443`), `etcd`, `kube-controller-manager`, `kube-scheduler`, `cert-manager` (`*.k8s-pre.os76.xyz`), and optional storage servers (NFS, Rook-Ceph backed by `/dev/vdb`, iSCSI).
1. **Two Workers (`kube-worker-1`, `kube-worker-2`)**: Each provisioned with 4 GB RAM and 2 vCPUs for multi-node scheduling, PodDisruptionBudget/TopologySpread drills, CNI pod-to-pod eBPF traffic, and **Cilium L2 LoadBalancer** announcements (`192.168.56.200:80/443` on `ens3`/`eth1` for `shared-gateway` / `lb.k8s-pre.os76.xyz`).
1. **Golden Image Bootstrapping**: Both `control-plane` and `worker` profiles boot from `k8s-node-1.37-golden` (pre-baked with `common`, `containerd`, and pinned `kubeadm`/`kubelet`/`kubectl` `1.37.0-1.1`).

![Default Topology Architecture](../images/default-topology-architecture.jpg)

---

## 2. Infrastructure & VM Inventory

Defined in [Errantfile.yaml](../../Errantfile.yaml) (`topologies.default`), [inventory/preprod/hosts.ini](../../inventory/preprod/hosts.ini), and [group_vars/preprod.yml](../../group_vars/preprod.yml):

| Node Name | Profile | IP (`errbr-56`) | Resources | Role |
| :--- | :--- | :--- | :--- | :--- |
| `kube-control-plane` | `control-plane` | `192.168.56.10` | 2 vCPU, 4 GB RAM, 25 GB root + 20 GB `/dev/vdb` | Control Plane, API Server (`:6443`), etcd, `cert-manager`, NFS, Rook-Ceph |
| `kube-worker-1` | `worker` | `192.168.56.21` | 2 vCPU, 4 GB RAM, 25 GB root | Worker Node |
| `kube-worker-2` | `worker` | `192.168.56.22` | 2 vCPU, 4 GB RAM, 25 GB root | Worker Node |

### Network & Cilium L2 LoadBalancer

- **`main` (`errbr-56`, `192.168.56.0/24`)**: Management SSH, Ansible, Kubernetes API (`192.168.56.10:6443`), and Cilium Pod CIDR (`10.1.0.0/16`).
- **Cilium L2 LoadBalancer (`192.168.56.200/29`)**: `CiliumLoadBalancerIPPool/homelab-lb-pool` + `CiliumL2AnnouncementPolicy/homelab-l2-policy` (`^eth1$`, `^ens3$`) expose `Gateway/shared-gateway` (`kube-public`) at `192.168.56.200:80/443` (`lb.k8s-pre.os76.xyz`) with `cert-manager` TLS (`*.k8s-pre.os76.xyz`).

---

## 3. Deploying & Verifying the Topology

```bash
cd k8s-homelab

# 1. Boot VMs, configure inter-node SSH, and provision NFS server
make preprod-up

# 2. Deploy Kubernetes, Cilium (with L2 LB), cert-manager, and NFS CSI
make preprod-deploy

# 3. Sync kubeconfig to your workstation (context: k8s-homelab-preprod)
make preprod-sync-kubeconfig
```

### Baseline Health Checks

```bash
# Check all 3 nodes are Ready
kubectl --context=k8s-homelab-preprod get nodes -o wide

# Verify Cilium eBPF dataplane and Hubble/SPIRE pods
kubectl --context=k8s-homelab-preprod -n kube-system get pods -l k8s-app=cilium

# Verify Cilium L2 LoadBalancer VIP (192.168.56.200) & Gateway TLS
kubectl --context=k8s-homelab-preprod -n kube-public get gateway shared-gateway
kubectl --context=k8s-homelab-preprod -n kube-system get lease | grep l2announce
curl -vk https://lb.k8s-pre.os76.xyz

# Optional: deploy CKA/CKS labs or additional storage
make preprod-cka-lab
make preprod-cks-lab
make preprod-ceph
```

---

## 4. Hands-On Verification Exercises

### Exercise 1: Cross-Node Pod-to-Pod Connectivity

Deploy two pods pinned to `kube-worker-1` and `kube-worker-2` and verify direct Cilium pod-to-pod reachability across `errbr-56`:

```bash
kubectl --context=k8s-homelab-preprod run probe-1 --image=ghcr.io/xenos76/netdrill:latest \
  --overrides='{"spec":{"nodeName":"kube-worker-1"}}' -- sleep infinity
kubectl --context=k8s-homelab-preprod run probe-2 --image=ghcr.io/xenos76/netdrill:latest \
  --overrides='{"spec":{"nodeName":"kube-worker-2"}}' -- sleep infinity
kubectl --context=k8s-homelab-preprod wait --for=condition=Ready pod/probe-1 pod/probe-2 --timeout=60s

PROBE2_IP=$(kubectl --context=k8s-homelab-preprod get pod probe-2 -o jsonpath='{.status.podIP}')
kubectl --context=k8s-homelab-preprod exec probe-1 -- ping -c 3 "$PROBE2_IP"
```

### Exercise 2: Snapshot & Revert Practice

Use Errant `disk-live` snapshots to save a clean cluster state before destructive CKA/CKS drills:

```bash
make cka-snapshot-save
# ... run destructive lab drill ...
make cka-snapshot-restore
```
