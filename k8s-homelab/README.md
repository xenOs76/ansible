# Kubernetes Homelab & Certification Lab Suite (`k8s-homelab`)

Modular Ansible automation suite to bootstrap, manage, and reset multi-node Kubernetes `1.37` clusters (`kubeadm` +
`containerd` + Cilium eBPF CNI) on Libvirt/KVM (Errant or Vagrant) and bare metal, supporting CKA, CKS, and CKNE labs.

---

## Architecture & Topologies

- **OS & Runtime**: Ubuntu 26.04 LTS (`k8s-node-1.37-golden`), `containerd` (`SystemdCgroup = true`), pinned `v1.37.0`
- **Networking & Ingress**: Cilium CNI (`10.1.0.0/16` Pod CIDR, `10.96.0.0/12` Service CIDR) with Cilium L2 LoadBalancer
  (`192.168.56.200/29` in preprod), Gateway API (`shared-gateway`), and `cert-manager` (`*.k8s-pre.os76.xyz` in
  preprod; Let's Encrypt DNS-01 for `*.k8s.os76.xyz` in `prod`; legacy Caddy disabled by default)
- **Errant Topologies ([docs/topologies/](docs/topologies/README.md))**:
  - **`default` (`preprod`)**: 1 Control Plane + 2 Workers on `errbr-56` ([guide](docs/topologies/default.md))
  - **`ha` (`preprod-ha`)**: 3 Control Planes (`Keepalived` + `HAProxy` VIP `192.168.56.9:8443`) + 1 Worker ([guide](docs/topologies/ha.md))
  - **`multus` (`preprod-multus`)**: 1 Control Plane + 1 Worker + 1 `service-host` (`go-httpbin` + `iperf3`) across
    `errbr-56` & `errbr-58` with Cilium + Multus Thick DaemonSet ([guide](docs/topologies/multus.md))

---

## Core Subsystems

- **Storage**: Kernel NFS (`/srv/nfsroot`, `make preprod-nfs` + `make preprod-nfs-csi`), Rook-Ceph (`/dev/vdb`,
  `make preprod-ceph`), LIO iSCSI (`make preprod-iscsi`), and Fibre Channel SAN (`make preprod-fc`).
- **CKA Staged Provisioning & Snapshots (`roles/cka_lab`)**: Reproducible stages (`Stage 0` bare -> `Stage 1`
  pre-bootstrap -> `Stage 2` CP-only -> `Stage 3` ready), `anna` trainee RBAC user, inter-node SSH, atomic
  `disk-live` snapshots (`make cka-snapshot-save` / `restore`), and sync of standalone `os76-cka-lab`.
- **CKS Security Lab (`roles/cks_lab`)**: `kube-bench`, `trivy`, `hadolint`, `kubesec`, `cosign`, `falco`, AppArmor &
  Seccomp profiles, NetworkPolicy/Hubble drills, and host attack-surface audit scripts (`make preprod-cks-lab`).

---

## Quickstart & Workflow Commands

All `Makefile` targets below are verified against [Makefile](Makefile); run inside Nix (`./scripts/shell.sh` or `direnv`).

### Cluster Lifecycle

```bash
# Default topology (preprod)
make preprod-up                  # Boot VMs, inter-node SSH, and NFS server
make preprod-deploy              # Deploy Kubernetes, Cilium L2 LB, cert-manager, NFS CSI
make preprod-sync-kubeconfig     # Sync credentials (context: k8s-homelab-preprod)
kubectl --context=k8s-homelab-preprod get nodes -o wide

# HA & Multus topologies
make preprod-ha-up && make preprod-ha-deploy
make preprod-multus-up && make preprod-multus-deploy
```

### CKA / CKS Labs & Snapshots

```bash
make preprod-stage-bare          # Stage 0: OS tuning & kernel modules only
make preprod-stage-prebootstrap  # Stage 1: containerd & k8s binaries (uninitialized)
make preprod-stage-cp-only       # Stage 2: Control plane + Cilium, workers unjoined
make preprod-stage-ready         # Stage 3: Full cluster ready

make cka-snapshot-save           # Save 'cka-baseline' snapshot
make cka-snapshot-restore        # Revert VMs to 'cka-baseline'
make preprod-cka-lab             # Deploy CKA trainee setup & lab suite
make preprod-cks-lab             # Deploy CKS security scenarios
```

### Storage, Upgrades & Teardown

```bash
make preprod-ceph                # Deploy Rook-Ceph (status: make preprod-ceph-status)
make preprod-iscsi               # Deploy standalone iSCSI target
make preprod-nfs                 # Deploy NFS server (CSI: make preprod-nfs-csi)
make preprod-multus-cni          # Reconcile Multus & service-host on preprod-multus

make preprod-reset               # Reset cluster state without destroying VMs
make preprod-destroy             # Destroy VMs and storage volumes
./scripts/run-playbook.sh -e preprod -p upgrade.yml --extra-vars "k8s_version=1.38.0-1.1"
```

---

## Quality Gates

```bash
make lint   # Runs yamllint, syntax checks, inventory graph, and ansible-lint (production)
```
