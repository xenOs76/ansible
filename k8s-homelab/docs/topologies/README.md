# `k8s-homelab` Errant Topologies

`k8s-homelab` defines three declarative Libvirt/KVM cluster topologies in [Errantfile.yaml](../../Errantfile.yaml), sharing the `ubuntu-26.04-golden` and `k8s-node-1.37-golden` base images while tailoring node counts, control-plane redundancy, and L2 networks for different lab and certification workflows.

---

## Topology Comparison

| Topology | Nodes | Subnets & Bridges | Primary Use Cases | Guide |
| :--- | :--- | :--- | :--- | :--- |
| **`default`** (`preprod`) | 1 Control Plane + 2 Workers | `192.168.56.0/24` (`errbr-56`), LB `192.168.56.200` | General homelab, CKA/CKS labs, Cilium L2 LB, NFS, Rook-Ceph, iSCSI, upgrades | [default.md](default.md) |
| **`ha`** (`preprod-ha`) | 3 Control Planes + 1 Worker | `192.168.56.0/24` (`errbr-56`), API VIP `192.168.56.9:8443`, LB `192.168.56.200` | High-availability API server, Keepalived + HAProxy failover, stacked etcd quorum | [ha.md](ha.md) |
| **`multus`** (`preprod-multus`) | 1 Control Plane + 1 Worker + 1 `service-host` | `192.168.56.0/24` (`errbr-56`, LB `192.168.56.200`) + `192.168.58.0/24` (`errbr-58`) | CKNE multi-interface pods, Cilium (`cni.exclusive=false`) + Multus, CNI chaining | [multus.md](multus.md) |

---

## Shared Cilium L2 LoadBalancer & TLS (`preprod*`)

All three preprod topologies share the same ingress/LB baseline (`roles/cilium` + `roles/cert_manager`):

- **Cilium LB-IPAM (`CiliumLoadBalancerIPPool/homelab-lb-pool`)**: Allocates `192.168.56.200/29` on `errbr-56`; `Gateway/shared-gateway` (`kube-public`) pins `192.168.56.200` (`lb.k8s-pre.os76.xyz`) on ports `80`/`443`.
- **Cilium L2 Announcements (`CiliumL2AnnouncementPolicy/homelab-l2-policy`)**: Worker nodes (`^eth1$`, `^ens3$`) answer ARP requests for `192.168.56.200` in eBPF without adding the VIP to the Linux interface.
- **TLS (`cert-manager`)**: Issues `shared-gateway-tls` (`*.k8s-pre.os76.xyz`, `k8s-pre.os76.xyz`) via `selfsigned-issuer` in preprod (and Let's Encrypt DNS-01 for `*.k8s.os76.xyz` in `prod`).

---

## Quick Lifecycle Commands

Each topology has dedicated `Makefile` targets and an isolated `kubeconfig` context:

- **Default (`k8s-homelab-preprod`)**: `make preprod-up && make preprod-deploy`
- **HA (`k8s-homelab-preprod-ha`)**: `make preprod-ha-up && make preprod-ha-deploy`
- **Multus (`k8s-homelab-preprod-multus`)**: `make preprod-multus-up && make preprod-multus-deploy`

To switch between topologies cleanly without port or IP conflicts on `192.168.56.0/24`, use `make preprod-switch-standard`, `make preprod-switch-ha`, or `make preprod-switch-multus`.
