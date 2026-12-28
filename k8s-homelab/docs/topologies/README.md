# `k8s-homelab` Errant Topologies

`k8s-homelab` defines three declarative Libvirt/KVM cluster topologies in [Errantfile.yaml](../../Errantfile.yaml), sharing the `ubuntu-26.04-golden` and `k8s-node-1.37-golden` base images while tailoring node counts, control-plane redundancy, and L2 networks for different lab and certification workflows.

---

## Topology Comparison

| Topology | Nodes | Subnets & Bridges | Primary Use Cases | Guide |
| :--- | :--- | :--- | :--- | :--- |
| **`default`** (`preprod`) | 1 Control Plane + 2 Workers | `192.168.56.0/24` (`errbr-56`) | General homelab, CKA/CKS labs, Cilium, Caddy, NFS, Rook-Ceph, iSCSI, upgrades | [default.md](default.md) |
| **`ha`** (`preprod-ha`) | 3 Control Planes + 1 Worker | `192.168.56.0/24` (`errbr-56`), VIP `192.168.56.9:8443` | High-availability API server, Keepalived + HAProxy failover, stacked etcd quorum | [ha.md](ha.md) |
| **`multus`** (`preprod-multus`) | 1 Control Plane + 1 Worker + 1 `service-host` | `192.168.56.0/24` (`errbr-56`) + `192.168.58.0/24` (`errbr-58`) | CKNE multi-interface pods, Cilium (`cni.exclusive=false`) + Multus, CNI chaining | [multus.md](multus.md) |

---

## Quick Lifecycle Commands

Each topology has dedicated `Makefile` targets and an isolated `kubeconfig` context:

- **Default (`k8s-homelab-preprod`)**: `make preprod-up && make preprod-deploy`
- **HA (`k8s-homelab-preprod-ha`)**: `make preprod-ha-up && make preprod-ha-deploy`
- **Multus (`k8s-homelab-preprod-multus`)**: `make preprod-multus-up && make preprod-multus-deploy`

To switch between topologies cleanly without port or IP conflicts on `192.168.56.0/24`, use `make preprod-switch-standard`, `make preprod-switch-ha`, or `make preprod-switch-multus`.
