# Kubernetes Ansible Homelab & Certification Labs

Production-grade Ansible automation for multi-node Kubernetes 1.37+ (`kubeadm` + `containerd` + Cilium CNI) running on
Libvirt/KVM via **Errant** (default, with golden images and `disk-live` snapshots), **Vagrant**, or bare metal,
featuring multi-topology clusters, staged VM provisioning, and hands-on training environments for **CKA**, **CKS**, and
**CKNE**.

---

## Highlights

| Component | Technology | Description |
| :--- | :--- | :--- |
| **Cluster Topology** | Kubernetes 1.37+ (upgradeable to 1.38), Ubuntu 26.04 | Multi-topology Libvirt/KVM automation (`default`, `ha`, `multus`) with golden image bootstrapping |
| **Networking & Ingress** | Cilium (eBPF) + Multus + Caddy | Gateway API (NodePort 30080/30443), Ingress (NodePort 31080), SPIRE mutual auth, and optional Multus dual-network attachments |
| **Security & Isolation** | Kubernetes User Namespaces (GA) & CKS Suite | Pod user namespaces, zero-trust NetworkPolicies, AppArmor, Seccomp, gVisor, Hubble UI, Trivy Operator, and `kube-bench` |
| **Storage Architecture** | Kernel NFS, Rook-Ceph, iSCSI | Core baseline NFS storage (`/srv/nfsroot`) with on-demand Ceph and iSCSI targets |
| **CKA Staged Provisioning** | 4-Stage VM Lifecycle & `disk-live` Snapshots | Intermediate staging (Bare, CRI, CP-only, Ready) with sub-second online Libvirt snapshots |

---

## Errant Topologies

`k8s-homelab` defines three declarative Libvirt/KVM topologies in
[`k8s-homelab/Errantfile.yaml`](./k8s-homelab/Errantfile.yaml), sharing `ubuntu-26.04-golden` and
`k8s-node-1.37-golden` base images. See [`k8s-homelab/docs/topologies/README.md`](./k8s-homelab/docs/topologies/README.md)
for the full overview and topology switching commands.

<!-- markdownlint-disable MD033 -->
<details>
<summary>Expand to view Errant topologies, lifecycle commands, and architecture diagrams</summary>

| Topology | Nodes | Subnets & Bridges | Primary Use Cases | Guide & Diagram |
| :--- | :--- | :--- | :--- | :--- |
| **`default`** (`preprod`) | 1 Control Plane + 2 Workers | `192.168.56.0/24` (`errbr-56`) | General homelab, CKA/CKS labs, Cilium, Caddy, NFS, Rook-Ceph, iSCSI, upgrades | [Guide](./k8s-homelab/docs/topologies/default.md) · [Diagram](./k8s-homelab/docs/images/default-topology-architecture.jpg) |
| **`ha`** (`preprod-ha`) | 3 Control Planes + 1 Worker | `192.168.56.0/24` (`errbr-56`), VIP `192.168.56.9:8443` | HA API server, Keepalived + HAProxy failover, stacked `etcd` quorum | [Guide](./k8s-homelab/docs/topologies/ha.md) · [Diagram](./k8s-homelab/docs/images/ha-topology-architecture.jpg) |
| **`multus`** (`preprod-multus`) | 1 Control Plane + 1 Worker + 1 `service-host` | `192.168.56.0/24` (`errbr-56`) + `192.168.58.0/24` (`errbr-58`) | CKNE multi-interface pods, Cilium (`cni.exclusive=false`) + Multus, CNI chaining | [Guide](./k8s-homelab/docs/topologies/multus.md) · [Diagram](./k8s-homelab/docs/images/multus-topology-architecture.jpg) |

```bash
cd k8s-homelab

# Default topology (context: k8s-homelab-preprod)
make preprod-up && make preprod-deploy

# HA topology (context: k8s-homelab-preprod-ha)
make preprod-ha-up && make preprod-ha-deploy

# Multus dual-network topology (context: k8s-homelab-preprod-multus)
make preprod-multus-up && make preprod-multus-deploy

# Cleanly switch between topologies without IP/port conflicts
make preprod-switch-standard   # or preprod-switch-ha / preprod-switch-multus
```

</details>
<!-- markdownlint-enable MD033 -->

---

## Quickstart

```bash
cd k8s-homelab

# 1. Boot preprod Libvirt VMs (Errant default)
make preprod-up

# 2. Deploy full cluster & sync workstation credentials
make preprod-deploy && make preprod-sync-kubeconfig

# 3. Intermediate staging states for CKA practice drills
make preprod-stage-bare          # Stage 0: OS tuning & kernel modules only
make preprod-stage-prebootstrap  # Stage 1: containerd & k8s binaries installed
make preprod-stage-cp-only       # Stage 2: CP initialized, workers unjoined
make preprod-stage-ready         # Stage 3: Full multi-node cluster ready

# 4. Instant snapshot backup and restore
make cka-snapshot-save           # Save 'cka-baseline' disk snapshot across all VMs
make cka-snapshot-restore        # Instant revert to baseline state

# 5. Deploy certification training labs
make preprod-cka-lab             # Node preparation (MOTD, SSH, user anna) & lab sync
make preprod-cks-lab             # CKS security hardening scenarios & tools
```

For full architecture details, role breakdowns, and storage workflows, see
[**`k8s-homelab/README.md`**](./k8s-homelab/README.md).

---

## Quality Gates

- **Ansible Lint**: Zero warnings or failures on `production` profile (`make lint`).
- **Linters**: Defensive Bash (`shellcheck`), `yamllint`, and `markdownlint-cli2`.
- **Reproducibility**: Hermetic Nix development environment (`k8s-homelab/shell.nix`).

---

## License

Licensed under the [MIT License](./LICENSE).
