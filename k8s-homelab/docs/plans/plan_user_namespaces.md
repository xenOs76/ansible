# Implementation Plan: Kubernetes User Namespaces (Preprod CKS Lab & Production)

## 1. Problem Statement & Goal

- **Upstream Specification**: [Kubernetes User Namespaces](https://kubernetes.io/docs/concepts/workloads/pods/user-namespaces/).
- **Target Workload**: Successfully schedule, start, and verify hardened Pods using `spec.hostUsers: false` and `spec.securityContext.supplementalGroupsPolicy: Strict`, specifically the CKS-28 challenge workload (`os76-cncf-lab/24-cks-microservice-vulnerabilities/07-pod-user-namespaces-and-groups/.solutions/SOLUTION.md`):
  - `spec.hostUsers: false` (Linux User Namespace isolation: container UID `0` maps to an unprivileged host UID).
  - `spec.securityContext.supplementalGroupsPolicy: Strict` (prevents implicit `/etc/group` merging from container images).
  - `spec.securityContext.seccompProfile.type: RuntimeDefault`.
  - Container hardening: `allowPrivilegeEscalation: false`, `readOnlyRootFilesystem: true`, `capabilities.drop: ["ALL"]`.
- **Current Gap**: While `k8s-homelab` already targets Kubernetes `v1.36.0-1.1` (where `UserNamespacesSupport`, `UserNamespacesPodSecurityStandards`, and `SupplementalGroupsPolicy` are all **GA**) and Ubuntu 26.04 LTS, the Ansible roles (`common`, `containerd`, `kubernetes_packages`, `control_plane`, `worker`) do not yet explicitly enforce or validate the kernel, sysctl, subordinate UID/GID (`/etc/subuid`, `/etc/subgid`), CRI/OCI runtime version, or node capability prerequisites required to guarantee that `hostUsers: false` Pods actually reach `Running`/`Ready` on both **preprod** (Vagrant CKS lab) and **production** (bare-metal/VM) clusters.

```mermaid
flowchart TD
    Pod["Pod Spec: hostUsers=false\nsupplementalGroupsPolicy=Strict"] --> APIServer["kube-apiserver (v1.36 GA)\nValidates mutual exclusivity\n(no hostNetwork/IPC/PID or raw volumeDevices)"]
    APIServer --> Kubelet["kubelet\nAllocates unique 65536-ID block\nfrom /etc/subuid & /etc/subgid (kubelet user)"]
    Kubelet --> CRI["containerd >= 2.0 (Config v3)\nReports features.userNamespaces=true"]
    CRI --> OCI["runc >= 1.2\nCreates CLONE_NEWUSER + idmap mounts"]
    OCI --> Kernel["Linux Kernel >= 6.3\nuser.max_user_namespaces > 0\ntmpfs/ext4/xfs/overlayfs idmap mounts"]
```

---

## 2. Upstream Requirements vs. Current `k8s-homelab` Baseline

| Requirement | Upstream Minimum | Current `k8s-homelab` State | Action Needed |
| :--- | :--- | :--- | :--- |
| **Kubernetes Version** | `1.33+` (Beta default-on), `1.36` (GA) | `1.36.0-1.1` (`group_vars/all.yml`) | Already satisfied; no feature gates required (`UserNamespacesSupport`, `UserNamespacesPodSecurityStandards`, `SupplementalGroupsPolicy` are GA). |
| **Linux Kernel** | `>= 6.3` (for `tmpfs` idmap mounts used by Secrets, ConfigMaps, ServiceAccount tokens, projected volumes) | Ubuntu 26.04 LTS in preprod (kernel `6.12+`); prod TBD | Add pre-flight kernel version assertion (`>= 6.3`) in `roles/common` so prod deployments fail fast on incompatible kernels. |
| **Node Filesystems** | `ext4`, `xfs`, `btrfs`, `tmpfs`, `overlayfs` (idmap-capable); **NFS unsupported** | Rootfs is `ext4`; `nfs-csi` & `rook-ceph-block` (`ext4`) available | Document storage compatibility matrix; assert `/var/lib/kubelet` and `/var/lib/containerd` sit on idmap-capable filesystems. |
| **Kernel Sysctl (`user.max_user_namespaces`)** | `> 0` (must accommodate node pod density) | Not explicitly managed in `k8s-sysctl.conf.j2` or `common.sh` | Set `user.max_user_namespaces = 65536` in `roles/common/templates/k8s-sysctl.conf.j2` and `scripts/common.sh`. |
| **Ubuntu AppArmor (`apparmor_restrict_unprivileged_userns`)** | Must not block `runc`/`containerd` userns creation | Ubuntu 26.04 defaults to `1` | Validate on preprod Ubuntu 26.04 with default value (`1`) first; **do not** globally disable in prod unless a verified runtime bug requires a temporary override. |
| **Container Runtime (CRI)** | `containerd >= 2.0` (or CRI-O `>= 1.25`) | `containerd.io` installed unpinned from Docker APT repo | Assert `containerd >= 2.0.0`, ensure Config Version 3 (`io.containerd.cri.v1.runtime`), and verify `crictl info` reports `user_namespaces: true`. |
| **OCI Runtime** | `runc >= 1.2` (or `crun >= 1.9` / `1.13+`) | Installed with `containerd.io`, version unchecked | Assert `runc >= 1.2.0` in `roles/containerd`. |
| **Subordinate IDs (`/etc/subuid`, `/etc/subgid`)** | Optional (auto-managed if absent), or explicit `kubelet` user with start `>= 65536` (multiple of `65536`) and count `>= 65536 * maxPods` | Not configured | Create system user `kubelet` (`/usr/sbin/nologin`) and configure deterministic non-overlapping range `kubelet:1048576:16777216` in `/etc/subuid` and `/etc/subgid`. |
| **Kubelet `idsPerPod`** | Default `65536` (configurable via `KubeletConfiguration.userNamespaces.idsPerPod`, multiple of `65536`) | Default (`65536`) | Expose `k8s_userns_ids_per_pod: 65536` in `group_vars/all.yml` for future tuning; keep default `65536`. |

---

## 3. Subordinate UID/GID Allocation Design

To guarantee deterministic, collision-free host UID/GID mapping across both preprod and production nodes:

1. **Dedicated System User**: Create a local system user named `kubelet` (shell `/usr/sbin/nologin`, no home directory, `system: true`). The kubelet service continues running as `root`; it only reads the `kubelet` entry in `/etc/subuid` and `/etc/subgid` to bound pod ID allocations.
1. **Non-Overlapping Range**:
   - **Start ID**: `1048576` (`16 * 65536`).
     - Satisfies Kubernetes requirements: `>= 65536` and an exact multiple of `65536`.
     - Avoids host reserved IDs (`0-65535`) and avoids Ubuntu's default `useradd` subordinate ranges (`100000+` assigned to `vagrant`, `xeno`, `anna`, etc.).
   - **Count**: `16777216` (`256 * 65536`).
     - Supports up to `256` user-namespaced Pods per node at `idsPerPod = 65536` (well above the default `maxPods = 110`, which requires `7208960`).
   - **Entries in `/etc/subuid` and `/etc/subgid`**:

     ```text
     kubelet:1048576:16777216
     ```

---

## 4. Phased Implementation Plan

### Phase 1: Group Variables & Defaults (`group_vars/all.yml`)

Add explicit, overridable variables in `k8s-homelab/group_vars/all.yml`:

```yaml
# Kubernetes User Namespaces (GA in v1.36)
k8s_userns_enabled: true
k8s_userns_min_kernel_version: "6.3"
k8s_userns_min_containerd_version: "2.0.0"
k8s_userns_min_runc_version: "1.2.0"
k8s_userns_max_user_namespaces: 65536
k8s_userns_subid_user: "kubelet"
k8s_userns_subid_start: 1048576
k8s_userns_subid_count: 16777216
k8s_userns_ids_per_pod: 65536
```

### Phase 2: Node OS, Sysctl & Subordinate IDs (`roles/common` & `scripts/common.sh`)

1. **Kernel & Filesystem Pre-Flight (`roles/common/tasks/user_namespaces.yml`)**:
   - Include from `roles/common/tasks/main.yml` when `k8s_userns_enabled | bool` (tagged `common`, `userns`).
   - Assert `ansible_kernel` version `>= k8s_userns_min_kernel_version` (`6.3`) using `ansible.builtin.version`.
   - Check filesystem type of `/var/lib` (or `/`) via `stat -f -c %T` and assert it is in `['ext2/ext3', 'ext4', 'xfs', 'btrfs', 'overlayfs']` (fail if `nfs` / `nfs4`).
1. **Sysctl Configuration**:
   - Add `user.max_user_namespaces = {{ k8s_userns_max_user_namespaces | default(65536) }}` to `roles/common/templates/k8s-sysctl.conf.j2`.
   - Mirror `user.max_user_namespaces = 65536` in `scripts/common.sh` (section 4) so Vagrant base VMs and `preprod-stage-bare` / `preprod-stage-prebootstrap` stages have the same baseline.
1. **Subordinate UID/GID Configuration (`roles/common/tasks/user_namespaces.yml`)**:
   - Create system group & user `kubelet` (`shell: /usr/sbin/nologin`, `create_home: false`, `system: true`).
   - Ensure `/etc/subuid` and `/etc/subgid` contain `kubelet:1048576:16777216` via `ansible.builtin.lineinfile` (anchored on `^kubelet:`).
   - Validate no overlap with existing entries in `/etc/subuid` and `/etc/subgid`.
1. **Ubuntu AppArmor Verification**:
   - Record current value of `kernel.apparmor_restrict_unprivileged_userns` during preprod verification.
   - Keep Ubuntu's default hardening enabled (`1`) as long as `runc >= 1.2` + `containerd >= 2.0` launches `hostUsers: false` pods cleanly. Only introduce a targeted AppArmor profile or documented workaround if Ubuntu 26.04 exhibits stacked-label denials.

### Phase 3: Container Runtime Assertions (`roles/containerd`)

1. **Version Checks (`roles/containerd/tasks/main.yml`)**:
   - Query `containerd --version` and `runc --version` after package installation.
   - Assert `containerd >= 2.0.0` and `runc >= 1.2.0` when `k8s_userns_enabled | bool`.
1. **Config Version 3 Consistency**:
   - Ensure `/etc/containerd/config.toml` generated by `containerd config default` is Config Version 3 (`io.containerd.cri.v1.runtime`) with `SystemdCgroup = true`.
   - Verify compatibility with `roles/cks_lab/tasks/scenario_gvisor.yml` (which already auto-detects `io.containerd.cri.v1.runtime` when appending the `runsc` handler).
1. **CRI Runtime Handler Verification**:
   - After `containerd` starts, verify via `crictl info` that the default `runc` runtime handler exposes `user_namespaces: true`.

### Phase 4: Cluster & Node Capability Verification (`roles/control_plane`, `roles/worker`)

1. **Kubelet Restart on Subordinate ID Changes**:
   - If `/etc/subuid` or `/etc/subgid` is modified on an already-joined node, notify `Restart kubelet` so kubelet reloads the subordinate ID range.
1. **Node Status Assertion**:
   - After control plane init and worker joins (`playbooks/site.yml`), verify that every Ready node reports `userNamespaces: true` in `kubectl get nodes -o jsonpath='{range .items[*]}{.metadata.name}: {.status.runtimeHandlers}{"\n"}{end}'`.

### Phase 5: CNI & Storage Compatibility Guidelines

1. **Cilium CNI**:
   - Cilium's eBPF datapath operates on network namespaces (`CLONE_NEWNET`), IPs, and security identities, so `hostUsers: false` application Pods work seamlessly with Cilium NetworkPolicies, Gateway API, Ingress, WireGuard encryption, and SPIRE mutual authentication.
   - **Rule**: Infrastructure DaemonSets (`cilium`, `falco`, `kube-proxy` if present) must remain `hostUsers: true` (default).
1. **Storage Drivers**:
   - **Supported with `hostUsers: false`**: `emptyDir`, `ConfigMap`, `Secret`, `downwardAPI`, `projected` (`tmpfs`), local `ext4`/`xfs` volumes, and **Rook-Ceph RBD (`rook-ceph-block`, `ext4`)**.
   - **Unsupported with `hostUsers: false`**: **NFS (`nfs-csi` / kernel NFS)** because the Linux NFS client does not support `idmap` mounts; raw block `volumeDevices` are disallowed by Kubernetes Pod validation.
   - **CKS & Prod Operational Rule**: Workloads requiring NFS PVCs must omit `hostUsers: false` (or set `hostUsers: true`); workloads requiring user namespace isolation should use `emptyDir`, projected volumes, or `rook-ceph-block`.

---

## 5. Preprod vs. Production Rollout Strategy

| Aspect | Preprod (Vagrant CKS Lab) | Production (`inventory/prod`) |
| :--- | :--- | :--- |
| **Provisioning Path** | `scripts/common.sh` + `make preprod-deploy` + `make preprod-cks-lab` | `playbooks/site.yml` (`-e prod`) |
| **Primary Validation Goal** | CKS-28 (`userns-app`) reaches `Running`/`Ready` with shifted UID map, strict supplemental groups, and `verify-challenge.sh` passes | All nodes pass pre-flight assertions, report `features.userNamespaces: true`, and pass the validation suite before cutover |
| **Hardening Posture** | Keep `apparmor_restrict_unprivileged_userns` at OS default unless proven blocking; `common_inter_node_ssh_enabled: true` | Strictly preserve Ubuntu AppArmor hardening; `common_inter_node_ssh_enabled: false`; Cilium WireGuard enabled |
| **Regression Guard** | Run `docs/validation/user-namespaces/validate-user-namespaces.sh` after `make preprod-deploy` | Gate production readiness on the dedicated verification playbook (`TODO.md`: `playbooks/verify.yml`) |

---

## 6. Validation Tests & Sample Files

Sample validation manifests and an automated verification script are stored in internal documentation at `k8s-homelab/docs/validation/user-namespaces/`:

- [`docs/validation/user-namespaces/README.md`](../validation/user-namespaces/README.md) — Usage guide and expected outcomes for all validation tests.
- [`docs/validation/user-namespaces/01-cks28-userns-pod.yaml`](../validation/user-namespaces/01-cks28-userns-pod.yaml) — CKS-28 parity Pod (`hostUsers: false`, `supplementalGroupsPolicy: Strict`, `seccompProfile: RuntimeDefault`, `allowPrivilegeEscalation: false`, `readOnlyRootFilesystem: true`, `capabilities.drop: [ALL]`).
- [`docs/validation/user-namespaces/02-userns-volumes-pod.yaml`](../validation/user-namespaces/02-userns-volumes-pod.yaml) — Exercises `tmpfs` idmap mounts (`ConfigMap`, projected ServiceAccount token, writable `emptyDir`) under `hostUsers: false`.
- [`docs/validation/user-namespaces/03-negative-hostnetwork-pod.yaml`](../validation/user-namespaces/03-negative-hostnetwork-pod.yaml) — Negative admission test (`hostUsers: false` + `hostNetwork: true`) that must be rejected by `kube-apiserver`.
- [`docs/validation/user-namespaces/validate-user-namespaces.sh`](../validation/user-namespaces/validate-user-namespaces.sh) — End-to-end validation runner (checks node `runtimeHandlers`, deploys/verifies positive pods, verifies `/proc/self/uid_map` remapping and strict supplemental groups, confirms negative pod rejection, and cleans up).

---

## 7. Future Automation: Dedicated Verification Playbook

Before deploying the production cluster, these validation checks (along with Cilium Ingress/Gateway, NetworkPolicies, Caddy TLS, StorageClasses, and control plane health) will be consolidated into a dedicated Ansible verification playbook (`playbooks/verify.yml`) runnable against both `preprod` and `prod` inventories (tracked in `k8s-homelab/TODO.md`).
