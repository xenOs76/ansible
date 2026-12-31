# Changelog

All notable changes to the `k8s-homelab` Kubernetes Ansible automation
suite will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Changed

- **Dedicated Kubernetes 1.37 Golden Node Image & Version Bump (`Errantfile.yaml`, `playbooks/golden_k8s_node.yml`, `group_vars/all.yml`)**:
  Moved the shared Kubernetes node layer (`common`, `containerd`, `kubernetes_packages`) into a dedicated
  `k8s-node-1.37-golden` image provisioned via `playbooks/golden_k8s_node.yml` for `control-plane` and `worker`
  profiles (keeping `ubuntu-26.04-golden` for `service-host`), removed redundant `scripts/common.sh` provisioners, and
  bumped `k8s_version` to `1.37.0-1.1` (`v1.37`) with upgrade target `1.38.0-1.1` (`v1.38`).

- **Errant `disk-live` Snapshots & Golden Step 0 Image (`Errantfile.yaml`)**:
  Switched `snapshot_mode` to `disk-live` and added the `ubuntu-26.04-golden` `images:` recipe (`builder: libvirt`)
  so OS upgrades are baked into the cached base image before Step 0.

- **Control-Plane & CKS Tooling Upgrades (`roles/control_plane_tools`, `roles/cks_lab`, `Errantfile.yaml`, `Vagrantfile`, `scripts/control-plane-tools.sh`)**:
  Bumped pinned tools to latest upstream releases (`k9s` `v0.60.0`, `etcdctl`/`etcdutl` `v3.6.8` matching the cluster
  etcd image, `glow` `3.1.0`, `kube-bench` `0.17.0`, `hadolint` `2.16.1`, `kubesec` `2.15.0`, `kube-linter` `0.8.3`,
  `cosign` `3.1.6`, and `trivy-operator` Helm chart `0.39.0`), fixed `hadolint`'s lowercase Linux release asset URL,
  and replaced existence-only checks with version-aware upgrade guards so existing VMs upgrade cleanly.
- **Cluster-Wide Inter-Node `/etc/hosts` & Bidirectional SSH (`roles/common`, `playbooks/inter_node_ssh.yml`, `Errantfile.yaml`, `Makefile`)**:
  Promoted inter-node `/etc/hosts` and bidirectional passwordless SSH setup from `roles/cka_lab` into
  `roles/common/tasks/inter_node_ssh.yml` across all `k8s_cluster` nodes (including multi-master HA control planes).
  Wired `playbooks/inter_node_ssh.yml` into `preprod-up` and `preprod-ha-up` (`Errantfile.yaml` and `Makefile`) and
  `site.yml` via `roles/common` while keeping `common_inter_node_ssh_enabled: false` in `group_vars/prod.yml`.
- **Cluster-Wide `kube-bench` Installation (`playbooks/cks_lab.yml`, `roles/cks_lab`)**:
  Extracted `kube-bench` installation into `install_kube_bench.yml` and added a `k8s_cluster` play in
  `playbooks/cks_lab.yml` so `make preprod-cks-lab` installs `kube-bench` on all control-plane and worker nodes.
- **Non-Interactive `kubectl delete` (`roles/control_plane`)**:
  Removed `~/.kube/kuberc` (`kuberc.j2` templates) and updated `user_kubeconfig.yml` to delete any existing
  `~/.kube/kuberc` so `kubectl delete` no longer prompts for interactive confirmation.

### Fixed

- **Environment-Scoped Certificate Domains & Preprod LB IP Pinning (`inventory/preprod-multus/hosts.ini`, `group_vars/`, `roles/cilium`, `roles/cert_manager`, `roles/caddy`)**:
  Added `[preprod:children]` to `inventory/preprod-multus/hosts.ini`, updated `cert_manager_domain_suffix` and
  `caddy_domain_suffix` to match `environment_name` (`^preprod`) as well as `groups` so all preprod topologies issue
  certificates for `k8s-pre.os76.xyz` while `prod` manages `k8s.os76.xyz`, scoped Cilium bootstrap TLS CN/SANs to
  `cert_manager_domain_suffix`, and pinned `cilium_gateway_shared_lb_ip: "192.168.56.200"` across preprod topologies.
- **Cilium L2 Announcements Interface Match & Agent Rollout (`group_vars/all.yml`, `roles/cilium`)**:
  Added `^ens3$` alongside `^eth1$` in `cilium_l2_interfaces` so `CiliumL2AnnouncementPolicy` answers ARP requests for
  `192.168.56.200/29` on Errant Ubuntu VMs (`ens3`) as well as Vagrant VMs (`eth1`), and restarted `ds/cilium` after
  `cilium upgrade` so startup-only flags like `enable-l2-announcements` take effect immediately.
- **`cert_manager` `recursiveNameservers` Port & Shared Gateway Secret Handoff (`roles/cert_manager`)**:
  Normalized `cert_manager_pdns_resolvers` to `<ip>:53` (fixing `cert-manager` `CrashLoopBackOff` on bare IPs like
  `100.94.213.41`), restricted `--dns01-recursive-nameservers` to `letsencrypt` mode with `extraArgs` drift
  reconciliation, and removed any unmanaged `shared-gateway-tls` bootstrap Secret before `Certificate` issuance.
- **CoreDNS `nfs-server.local` Regex Backreference Bug (`roles/nfs_server`)**:
  Replaced `\\1` with `\\g<1>` in `roles/nfs_server/templates/coredns-cm.yaml.j2` so re-running the NFS role
  against an existing `nfs-server.local` Corefile entry does not fail with `invalid group reference 11` when
  the replacement IP starts with a digit.
- **Cloud-Init `/etc/hosts` Wipe Across Disk-Snapshot Reboots (`roles/common`)**:
  Disabled the `update_etc_hosts` module in `/etc/cloud/cloud.cfg` and mirrored `k8s_cluster` node entries into
  `/etc/cloud/templates/hosts.debian.tmpl` inside `roles/common/tasks/inter_node_ssh.yml` so cluster hostname
  resolution and inter-node SSH persist across VM reboots when cloud-init `user-data` sets `manage_etc_hosts: true`.
- **Cilium Cold-Boot Readiness Timeout (`roles/cilium`)**:
  Increased `cilium_wait_duration` from `5m` to `10m` and disabled interactive progress output
  (`--interactive=false`) on `cilium status --wait` so fresh VM deployments pulling Cilium, Envoy, and
  SPIRE images do not time out during initial BPF endpoint regeneration.
- **Cilium SPIRE Server Socket & `cilium-init` UID Mismatch (`roles/cilium`)**:
  Set `authentication.mutual.spire.install.server.securityContext.runAsUser=0` (configurable via
  `cilium_mutual_auth_spire_server_run_as_user`) on Cilium install/upgrade with drift detection so
  `ghcr.io/spiffe/spire-server:1.15.5` (which defaults to UID `1000`) can bind the root-owned `hostPath`
  socket directory (`/tmp/spire-server/private/api.sock`) and share UID `0` with the `cilium-init` sidecar
  that registers SPIRE entries via `/proc/<pid>/root`.
- **gVisor `runsc` Containerd 2.x Runtime Registration (`roles/cks_lab`)**:
  Updated `scenario_gvisor.yml` to detect the containerd CRI plugin namespace in `/etc/containerd/config.toml`
  (`io.containerd.cri.v1.runtime` on containerd 2.x vs `io.containerd.grpc.v1.cri` on 1.x) before registering
  the `runsc` runtime handler.

### Added

- **Cilium Bare-Metal L2 LoadBalancer & `cert-manager` TLS Automation (`roles/cilium`, `roles/cert_manager`, `playbooks/cert_manager.yml`, `playbooks/site.yml`, `group_vars/`)**:
  Enabled Cilium LB-IPAM (`CiliumLoadBalancerIPPool`) and L2 Announcements (`CiliumL2AnnouncementPolicy`) on worker
  nodes (`192.168.1.150/32` on `prod`, `192.168.56.200/29` on `preprod`), switched `shared-gateway` and Cilium Ingress
  to `LoadBalancer` (`80`/`443`), added `roles/cert_manager` (`selfsigned-issuer` in `preprod`; Let's Encrypt DNS-01
  via `cert-manager-webhook-pdns` targeting `franti` in `prod`), and gated `roles/caddy` behind `caddy_enabled: false`
  in `site.yml` while keeping `roles/caddy` and `playbooks/caddy.yml` intact for rollback.
- **Multus Bandwidth-Limited Storage Network Lab & `go-httpbin` (`roles/service_host`, `docs/topologies/multus.md`)**:
  Replaced the static `nginx` HTTP responder on `service-host` (`192.168.58.30:80`) with a pinned `go-httpbin`
  (`v2.26.0`) systemd unit (`DynamicUser=yes` + `CAP_NET_BIND_SERVICE`), added an `iperf3-server` systemd service
  bound to `192.168.58.30:5201`, and extended the `preprod-multus` guide with a CNI chaining vs. Multus delegation
  breakdown and hands-on `bridge` + `bandwidth` (1 Mbps) storage-network exercises measured via `iperf3` from
  `netdrill` pods.
- **Multus + Cilium Dual-Network Automation & Documentation (`roles/multus`, `roles/service_host`, `roles/cilium`, `group_vars/preprod_multus.yml`, `playbooks/multus.yml`, `playbooks/site.yml`, `Makefile`, `docs/topologies/`)**:
  Completed the `preprod-multus` Errant topology automation with `cilium_cni_exclusive: false` support in `roles/cilium`,
  a minimal `roles/multus` role deploying the pinned `v4.2.4` Multus Thick DaemonSet, a `roles/service_host` role
  running `nginx` on `192.168.58.30:80` for secondary-interface client-IP verification, `preprod-multus-*` Makefile
  targets, and unified `docs/topologies/` guides (`README.md`, `default.md`, `ha.md`, `multus.md`) with architecture
  diagrams.
- **Multus Dual-Subnet Topology (`Errantfile.yaml`, `inventory/preprod-multus/hosts.ini`, `scripts/run-playbook.sh`, `scripts/sync-kubeconfig.sh`)**:
  Added the `multus` Errant topology (`kube-control-plane`, `kube-worker-1`, `service-host`) with dual `main`
  (`192.168.56.0/24`) and `service` (`192.168.58.0/24`) subnets for multi-network container testing.
- **Kubernetes User Namespaces Prerequisites & Validation Suite (`roles/common`, `roles/containerd`, `playbooks/site.yml`, `scripts/common.sh`, `docs/validation/user-namespaces/`)**:
  Enforced kernel (`>= 6.3`), idmap-capable `/var/lib` filesystem, `user.max_user_namespaces = 65536`, dedicated
  `kubelet` subordinate ID ranges (`1048576:16777216` in `/etc/subuid` and `/etc/subgid` with overlap checks),
  `containerd >= 2.0` / `runc >= 1.2` Config v3 runtime assertions, and node `status.runtimeHandlers`
  `userNamespaces=true` verification across preprod and prod; added implementation plan and standalone validation
  manifests/runner for CKS-28 parity (`hostUsers: false` + `supplementalGroupsPolicy: Strict`).
- **CKS `bom` SBOM CLI Tool (`roles/cks_lab`)**:
  Added pinned `kubernetes-sigs/bom` (`v0.8.0`, dual `amd64`/`arm64`) installation and verification to
  `roles/cks_lab/tasks/scenario_tools.yml` and updated the CKS training MOTD and documentation.
- **Cilium SPIRE Mutual Authentication & Prod WireGuard Encryption (`roles/cilium`, `group_vars/`)**:
  Enabled Cilium Mutual Authentication (`authentication.mutual.spire.enabled=true`) with bundled in-memory SPIRE
  (`cilium-spire` namespace, `dataStorage.enabled=false`) across `cilium install`/`cilium upgrade` with ConfigMap
  drift detection and SPIRE rollout verification. Added transparent WireGuard encryption support
  (`cilium_encryption_enabled`), disabled by default for CKS lab exercises and enabled in `group_vars/prod.yml`.
- **Shared Cilium Gateway on HostNetwork Ports 30080/30443 (`roles/cilium`, `scripts/cni-*.sh`)**:
  Enabled `gatewayAPI.hostNetwork.enabled=true` and provisioned a shared `Gateway` (`shared-gateway` in
  `kube-public`) with cross-namespace routing (`allowedRoutes.namespaces.from: All`) on HTTP `30080` and
  HTTPS `30443` backed by an auto-generated default self-signed TLS secret (`shared-gateway-tls`).
- **CKS Inter-Node `/etc/hosts` & Bidirectional SSH (`playbooks/cks_lab.yml`, `roles/cka_lab`)**:
  Wired `roles/cka_lab/tasks/scenario_inter_node_ssh.yml` into `playbooks/cks_lab.yml` via `include_role` so
  `make preprod-cks-lab` propagates all `k8s_cluster` `/etc/hosts` entries and configures passwordless SSH across all
  cluster nodes (both control plane and workers).

## [2.0.0] - 2026-11-19

### Changed

- **Trivy APT Repository & Unpinned Upgrades (`roles/cks_lab`)**:
  Switched `trivy` installation from a pinned GitHub `.deb` release to Aqua Security's official APT repository
  (`state: latest`, unpinned and unheld) so both playbook runs and `apt upgrade` stay on the latest version.

### Added

- **Interoperable Errant VM Provider & Step Snapshots (`Errantfile.yaml`, `Makefile`, `scripts/`)**:
  Added `Errantfile.yaml` with `standard` and `ha` topologies, dual `virtiofs` mounts (`/errant` and `/vagrant`),
  and the 3-step CKS study trunk (`preprod-up`, `preprod-deploy`, `preprod-cks-lab`). Added `VM_PROVIDER`
  auto-detection (`vagrant` | `errant`) across `Makefile`, `run-playbook.sh`, `sync-kubeconfig.sh`, and `shell.nix`,
  plus `preprod-up-bare`, `preprod-snapshot-run`, and `preprod-snapshot-revert` for ad-hoc branched `errant steps`
  checkpoints.
- **On-Demand CKS Cluster Addons (`roles/cks_lab`, `Makefile`)**:
  Added opt-in `Makefile` targets and Ansible tasks (disabled by default) to install Aqua Trivy Operator via Helm
  (`make preprod-cks-trivy-operator`, using `ClientServer` mode with a built-in Trivy Server caching `trivy-db` on
  `nfs-csi` and `alternateReportStorage` persisting report artifacts on `nfs-csi`) and enable Cilium Hubble Relay &
  Hubble UI (`make preprod-cks-hubble-ui`, or both via `make preprod-cks-addons`) for in-cluster vulnerability
  reporting and visual network/firewall flow inspection.
- **Makefile Help Reorganization & Production Deploy Target (`Makefile`, `inventory/prod/hosts.ini`)**:
  Reorganized `make help` into logical sections separating whole-cluster lifecycle/deployment targets from
  individual-role targets across Preliminaries, Preprod, Preprod HA, CKA/CKS Lab, and Prod. Added `make prod-deploy`
  and `environment_name=prod` in the production inventory.

### Fixed

- **Cluster-Wide `nfs-server.local` `/etc/hosts` & CoreDNS Propagation (`roles/nfs_server`)**:
  Updated `roles/nfs_server` to propagate the `nfs-server.local` mapping both to `/etc/hosts` across all `k8s_cluster`
  nodes via `delegate_to` (including when `site.yml` is run with `--tags storage` or `--tags nfs_server`) and into
  the `kube-system/coredns` `ConfigMap` `Corefile` `hosts` block when the cluster is initialized.
- **NFS CSI StorageClass & Cluster-IP Export Scoping (`group_vars/all.yml`, `playbooks/site.yml`, `roles/nfs_server`)**:
  Enabled `nfs_csi_enabled` by default so `make preprod-deploy` deploys the `csi-driver-nfs` Helm chart and `nfs-csi`
  `StorageClass`. Restricted `nfs_server` `/etc/exports` entries to the individual IPs of cluster nodes in
  `k8s_cluster` instead of an entire `/24` subnet, and removed `fsid=0` from `nfs_export_options` so NFSv4.1 clients can
  mount `/srv/nfsroot` by full path.
- **Cilium CNI & Gateway API Version Alignment (`roles/cilium`, `group_vars/all.yml`, `scripts/`)**:
  Updated Cilium CNI to `1.20.4`, Cilium CLI to `v0.20.3`, Hubble CLI to `v1.20.4`, and Gateway API experimental CRDs
  to `v1.6.3`. Added explicit `--version` pinning during Cilium installation/upgrade and a readiness wait for the
  `ciliumgatewayclassconfigs.cilium.io` CRD before applying the `cilium-nodeport` `GatewayClass`.

## [1.6.0] - 2026-11-08

### Added

- **CKA Lab Architecture Decoupling & Standalone Repository (`os76-cka-lab`)**:
  Decoupled the hands-on CKA curriculum into an independent private repository (`os76-cka-lab`) featuring 42
  active-recall challenges across 21 chapters, progressive hints, automated validation, and the POSIX/Bash `./ckalab`
  CLI runner. Modernized `roles/cka_lab` to automatically synchronize the standalone suite into `/home/vagrant/cka/`
  via `ansible.posix.synchronize` and maintain trainee credentials (`anna`) and inter-node SSH access.
- **Reproducible Multi-Stage VM Provisioning & Snapshot Management (`Makefile`, `playbooks/`)**:
  Introduced intermediate VM staging playbooks and Makefile targets to prepare clean environments for any CKA drill:
  Stage 0 Bare Nodes (`make preprod-stage-bare`), Stage 1 Pre-bootstrap (`make preprod-stage-prebootstrap`), Stage 2
  Control Plane Only (`make preprod-stage-cp-only`), and Stage 3 Ready Cluster (`make preprod-stage-ready`). Added
  instant atomic Libvirt disk snapshot targets (`make cka-snapshot-save`, `make cka-snapshot-restore`).
- **Cilium Dual Ingress and Gateway API Management (`roles/cilium`, `scripts/`)**:
  Configured Cilium to concurrently manage classic Kubernetes Ingress (`networking.k8s.io/v1`) on NodePort 31080/31443
  and Gateway API (`gateway.networking.k8s.io/v1`) on NodePort 30080/30443 without port collisions, supporting
  advanced HTTPRoute filtering, TLSRoute SNI passthrough, and traffic splitting.
- **Control Plane Tooling & Productivity Ergonomics (`roles/control_plane_tools`, `roles/control_plane`)**:
  Integrated pinned `krew` (`v0.5.0`) plugin manager, `kubectl-cyclonus` (`v0.2.1`) NetworkPolicy analyzer, and `glow`
  markdown viewer into control plane automation, alongside shell productivity aliases (`kdo`, `know`, `etcdctl`).
- **CKS Security Training Scenarios (`roles/cks_lab`)**:
  Expanded CKS practice lab with zero-trust NetworkPolicy microsegmentation, cloud metadata endpoint protection
  (`169.254.169.254/32`), AppArmor/Seccomp profiles, and static policy auditing via `kubectl-cyclonus`.

### Changed

- **Baseline Storage Decoupling & Core NFS Standardization (`roles/common`, `playbooks/`)**:
  Streamlined default cluster provisioning by decoupling Ceph (`roles/rook_ceph`) and iSCSI (`roles/iscsi_target`)
  into strictly on-demand auxiliary playbooks (`make preprod-ceph`, `make preprod-iscsi`), keeping NFS as the
  lightweight core storage baseline.
- **Static Pod & Kubelet Diagnostics Modernization (`roles/cka_lab`)**:
  Refactored static pod and kubelet break-fix drills with authentic failure modes (unparseable YAML, corrupted CRI
  socket, systemd drop-ins) compatible with Kubernetes 1.34+ GA behavior and isolated manifest backup paths.

### Removed

- **Legacy CKA Templates & Monolithic Playbook Tasks (`roles/cka_lab`)**:
  Pruned 695 redundant Jinja2 template files and 20 monolithic scenario tasks from `roles/cka_lab`, migrating all
  manifests and drill logic to native YAML and bash scripts in the standalone `os76-cka-lab` repository.

### Fixed

- **Cilium Service Routing & Hubble Scope (`roles/cilium`, `scripts/`)**:
  Restored standard `kube-proxy` service routing mode to eliminate bootstrapping deadlocks, and restricted Hubble CLI
  installation to standalone binary deployment without invoking mutating in-cluster commands.
- **Manifest Syntax & Test Suite Alignments (`roles/cka_lab`)**:
  Corrected Ingress and Gateway API spec declarations, fixed headless service manifest paths, and added pre-test
  cleanups to NetworkPolicy test harnesses.

## [1.5.2] - 2026-10-20

### Changed

- **CKA Lab Execution Scope Optimization (`playbooks/cka_lab.yml`)**:
  Restricted CKA lab scenario deployment play to `control_plane[0]` instead of all control plane nodes. In HA
  topologies, staging `~/cka` and executing practice resource drills is now scoped exclusively to the primary
  controller (`kube-cp-1`), preventing redundant execution, unnecessary fact gathering, and duplicate drills across
  secondary control plane nodes.

## [1.5.1] - 2026-10-20

### Added

- **Pre-Upgrade API Deprecation Auditing & Two-Tier Simulation (`roles/cka_lab`, `~/cka/16-upgrade/`)**:
  Integrated Fairwinds Pluto pre-upgrade deprecation scanning as Phase 0 (`00-pre-upgrade-deprecations/`) before node
  upgrades. Implemented a two-tier architecture: Tier 1 offline static manifests and synthetic Helm release secrets for
  Pluto audits targeting Kubernetes v1.37 (`--target-versions k8s=v1.37.0`), and Tier 2 live loadable v1.36 resources
  (practice `AppService` CRD with deprecated `v1beta1` and GA `v1`, native `Service.spec.externalIPs`, and
  `Pod.spec.serviceAccount`) with automated loader, cleanup, and Prometheus metric auditing.
- **Chronological Node Upgrade Order Enforcement (`roles/cka_lab`, `~/cka/16-upgrade/`)**:
  Restructured upgrade drill workflow to strictly enforce all control planes (primary and secondary) reaching target
  version parity before worker node maintenance: Phase 0 Pre-Upgrade Deprecations, Phase 1 Primary Control Plane, Phase
  2
  Secondary Control Planes, and Phase 3 Worker Nodes.

## [1.5.0] - 2026-10-19

### Added

- **High-Availability (HA) Multi-Master Control Plane (`roles/ha_control_plane`, `Makefile`)**:

  Introduced a production-ready 3-node HA control plane profile (3 CPs @ 2560 MB RAM + 1 Worker @ 2048 MB RAM) within a
  10 GB memory budget. Automated co-located HAProxy load balancing on port 8443, Keepalived VRRP floating VIP
  (`192.168.56.9`), automated certificate key upload during `kubeadm init`, secondary control plane join orchestration,
  and dedicated Makefile targets (`make preprod-ha-up`, `make preprod-switch-ha`).
- **HAProxy Native Prometheus Metrics, Terminal Observability & Management (`roles/ha_control_plane`)**:
  Integrated native Prometheus metrics exporter on dedicated port `8405` (`/metrics`) with root redirection and log
  suppression, real-time web stats (`/stats`), administrative UNIX socket (`/run/haproxy/admin.sock`), and `hatop`
  interactive CLI terminal monitor with system-wide alias support.
- **Fibre Channel (FC) SAN Storage Emulator & Drills (`roles/fc_san`, `playbooks/fc.yml`, `roles/cka_lab`)**:
  Introduced enterprise dual-fabric Fibre Channel SAN storage emulator role with backing sparse LUNs (`/srv/fc/`),
  management CLI (`fc-san-ctl`), canonical udev path mappings (`/dev/disk/by-path/`), and CKA drills covering raw block
  volumes, static PV/PVC lifecycles, multipath failover, and online LUN expansion.
- **CKA Cluster Installation, HA Upgrade & Hands-on Modules (`roles/cka_lab`, `~/cka/`)**:
  Expanded training suite to 19 sequentially numbered modules (`00-cluster-installation` through `19-ha-cluster`).
  Added bare-node `kubeadm` bootstrapping, multi-master upgrade rehearsal scripts (`04-ha-upgrade-sequence.sh`,
  `mock-secondary-cp-upgrade.sh`), secondary join multi-NIC advertise IP guidance, and hands-on drills for
  Deployments, Pods, ConfigMaps, Secrets, Scheduling, and K8s v1.36 GA User Namespaces.
- **Kubernetes v1.36 Baseline & v1.37 Rolling Upgrade Suite (`group_vars`, `roles/upgrade`)**:
  Bumped baseline cluster installation to v1.36 across Vagrant provisioning and inventory defaults, and updated
  automated rolling upgrade playbooks to target v1.37 with serialized control plane upgrades and node drain/uncordon.
- **Documentation & Formatting Quality Gates (`scripts/check-readme-line-length.py`)**:
  Introduced automated 120-character line length validation for READMEs and markdown templates with pre-commit hooks,
  `scripts/format-readme-line-length.py`, cluster-wide `vim` editor defaults, and global YAML indentation standards.

### Changed

- **HA Control Plane Deep Layer 7 Health Checking & Split-Brain Mitigation (`roles/ha_control_plane`)**:
  Upgraded Keepalived to use active HTTP probes against HAProxy port 8443 (`curl -kfs ... /livez`) with priority
  penalization (`weight -20`), `script_user nobody` security, and unified `state BACKUP` across all nodes to eliminate
  split-brain election races. Upgraded HAProxy backend health checking to Layer 7 HTTP checks over SSL probing
  Kubernetes `/readyz` with status 200 and body `ok` assertions.
- **HA Preprod Scenarios, Make Aliases & NFS Decoupling (`group_vars/preprod_ha.yml`, `Makefile`)**:
  Decoupled NFS server automation from HA cluster boot to keep VM lifecycle focused, added on-demand `preprod-ha-nfs`,
  introduced `preprod-cka` and `preprod-ha-cka` Makefile aliases, and scoped enabled CKA lab scenarios dynamically
  for HA preprod testing.
- **Storage Export Standardization & Ceph Lab Consolidation (`roles/nfs_server`, `roles/cka_lab`)**:
  Standardized cluster NFS export root to `/srv/nfsroot` with backward-compatible symlinks (`/exports`), and
  consolidated Ceph block, CephFS, and Ceph NFS exercises into a unified on-demand storage module (`06-ceph/`).
- **CKA Lab Walkthrough Guides & Terminal Formatting (`roles/cka_lab`)**:
  Refactored all 22 walkthrough guides and master navigation templates to 120-character wrapping for optimized terminal
  rendering in `glow`, enhanced addon prerequisite reminders, and resolved Gateway Fabric/Ingress port collisions.

### Fixed

- **HAProxy & Keepalived Service Bootstrap Failures (`roles/ha_control_plane`)**:
  Resolved HAProxy listener timing by replacing deferred restarts with immediate syntax checks and port wait assertions.
  Fixed Keepalived startup issues via dynamic interface discovery, RFC 2338 8-character `auth_pass` truncation, and
  pre-flight configuration tests.
- **NGINX Gateway Fabric CRD Conflicts & Admission Syntax (`roles/cka_lab`)**:
  Resolved Helm Server-Side Apply manager conflicts for `gateway.nginx.org` CRDs, and corrected `kubectl run` admission
  flags in scheduling capacity governance tutorial guides.

## [1.4.3] - 2026-10-14

### Added

- **Automated Daily etcd Backup & Retention (`roles/control_plane`, `roles/cka_lab`, `scripts/etcd-backup.sh`)**: Added
  automated daily etcd snapshot backups scheduled via systemd timer (`etcd-backup.timer`, `OnCalendar=daily`,
  `Persistent=true`) with health validation, endpoint TLS extraction, timestamped filenames, `etcdctl` status
  verification, and automated 7-day retention pruning, backed by a dedicated practice scenario (`02-automated-backup/`)
  with automated test validation.

- **Hands-on CKA Exam Practice Scenarios & Curricula (`roles/cka_lab`, `~/cka/`)**: Expanded exam training suite with
  manual client certificate and context creation drills (`~/cka/rbac/manual-user/`), static pod TLS discovery and etcd
  restore workflows, kubeadm node maintenance drills, speed JSONPath challenge harnesses, CoreDNS break-fix scenarios,
  multi-namespace microsegmentation NetworkPolicies, faulty pod isolation autopsy patterns, and PriorityClass preemption
  testing, all cross-referenced with official CNCF exam documentation links.
- **Ceph Cloud-Native Storage & Dynamic StorageClasses (`roles/rook_ceph`, `roles/nfs_server`, `roles/cka_lab`,
  `playbooks/ceph.yml`)**: Added dual Ceph block (RBD) and shared filesystem (CephFS / CephNFS) provisioning for
  multi-replica ReadWriteMany workloads with dynamic StorageClasses (`03-ceph-nfs-sc.yaml`, `03-cephfs-sc.yaml`) and
  verification suites.
- **Control Plane CLI & Terminal Ergonomics (`roles/control_plane_tools`, `scripts/control-plane-tools.sh`)**:
  Configured system-wide and user bash alias (`glow="glow -s tokyo-night -w 150"`) for styled Tokyo-Night 150-column
  markdown rendering across `/etc/profile.d/glow.sh` and user `.bashrc`.

### Fixed

- **Kustomize Deprecated `commonLabels` Warning (`roles/cka_lab`)**: Migrated overlay `kustomization.yaml` templates to
  Kustomize v5 `labels` transformer directive (`includeSelectors: true`), eliminating deprecation warnings during
  `kubectl apply -k` and `kubectl kustomize`.
- **Vagrant Secondary Storage Volume Collisions (`Vagrantfile`)**: Configured `allow_existing: true` on the secondary
  disk definition (`/dev/vdb`) for `kube-control-plane` to prevent `virStorageVolCreateXML` collisions during cluster
  recreation.
- **Rook-Ceph CSI Provisioner Scheduling (`roles/rook_ceph`, `group_vars/all.yml`)**: Added control-plane tolerations
  and tuned provisioner replica counts to prevent memory exhaustion and unschedulable pod warnings on worker nodes.

## [1.4.2] - 2026-10-11

### Added

- **Confidential PowerDNS Resolvers for ACME (`roles/caddy`, `group_vars/all.yml`)**: Configured SOPS-encrypted DNS
  resolver settings (`caddy_resolvers` / `POWERDNS_RESOLVERS`) for Caddy's PowerDNS DNS-01 ACME challenge propagation,
  resolving DNS propagation timeouts in split-horizon and local LAN environments with secure file injection (`0600
  root:caddy`) and `no_log: true` masking.

### Changed

- **Caddy Ingress Reverse Proxy (`group_vars/all.yml`)**: Updated default upstream Caddy version to `v2.11.7`.

## [1.4.1] - 2026-10-10

### Added

- **Dynamic NFS CSI Provisioning (`roles/nfs_csi`, `roles/cka_lab`, `playbooks/nfs_csi.yml`)**: Automated dynamic PV
  provisioning via the official Kubernetes SIG Storage NFS CSI Driver (`csi-driver-nfs`), supporting both production
  cluster rollouts (`playbooks/nfs_csi.yml`) and dedicated CKA hands-on drills (`~/cka/storage-classes/` and
  `~/cka/volumes/08-nfs-csi`) with ReadWriteMany shared workloads and automated test runners.
- **NGINX Gateway Fabric & Ingress Scenarios (`roles/cka_lab`)**: Comprehensive Gateway API drills with version-pinned
  CRDs, NodePort routing, and hostname filtering via `httpbingo`, complemented by an Ingress-NGINX practice installer
  for CKA exam coverage.

### Changed

- **NFS Server Export Directory (`roles/nfs_server`, `group_vars/all.yml`)**: Standardized root NFS share directory to
  `/exports` across lab environments, volume templates, and dynamic storage configurations.

### Fixed

- **CKA Lab Volume Directory Initialization (`roles/cka_lab`)**: Automatically create export directory paths with write
  permissions prior to copying sample files, ensuring clean isolated execution of `cka_lab.yml`.

## [1.4.0] - 2026-10-08

### Added

- **CKS Certification Lab Suite (`roles/cks_lab`, `playbooks/cks_lab.yml`)**: Provisioned hands-on exam training
  environment on control plane with automated security tooling (`kube-bench`, `trivy`, `hadolint`, `kubesec`, `cosign`),
  multi-node AppArmor profiles and kernel enforcement (`k8s-deny-write`, `k8s-deny-network`), Seccomp profiles
  (`audit.json`, `fine-grained.json`), native K8s 1.30+ security context drills, and system footprint audit scripts.
- **NFS Shared Storage (`roles/nfs_server`, `playbooks/nfs.yml`)**: Dedicated NFS kernel storage server role provisioned
  automatically during VM boot (`make preprod-up`) across preprod and prod environments.
- **iSCSI Target & Storage Scenarios (`roles/iscsi_target`, `roles/cka_lab`)**: Standalone Linux-IO (LIO) target server
  with declarative file-backed LUNs, initiator tooling, and CKA volume drills for direct mounts, raw block devices, and
  static PV/PVC bindings.
- **Ceph RBD Practice Drills (`roles/cka_lab`)**: Block storage practice scenarios covering ext4 dynamic volumes, raw
  block devices, Ceph CSI static bindings, and live online volume expansion.
- **Rook-Ceph Block Storage (`roles/rook_ceph`)**: Cloud-native Ceph orchestration backed by dedicated virtual disk on
  the control plane with dynamic storage class provisioning.
- **Control Plane Tooling (`roles/control_plane_tools`)**: Consolidated official `glow` CLI viewer package installation
  into control plane bootstrap tooling.

### Fixed

- **Cross-Node Task Delegation (`inventory/preprod/hosts.ini`)**: Configured per-host SSH private keys in preprod
  inventory to resolve authentication failures during delegated execution across cluster nodes.
- **CKS Multi-Node Template Rendering (`roles/cks_lab`)**: Resolved list indexing in cartesian product loops for
  AppArmor and Seccomp profile distribution.
- **Storage & CSI Configurations (`roles/cka_lab`, `roles/rook_ceph`)**: Corrected Ceph CSI driver domain to
  `.csi.ceph.com` and pinned static iSCSI claims to empty StorageClass to prevent admission binding deadlocks.
- **VM Disk Provisioning & Cleanup (`Vagrantfile`, `Makefile`)**: Expanded base root disk sizing to 25GB to eliminate
  kubelet disk pressure, and automated secondary volume removal on destroy.

## [1.3.0] - 2026-10-02

### Added

- **CKA Training Lab Suite (`roles/cka_lab`)**: Provisioned 15+ hands-on exam practice scenarios via `make
  preprod-cka-lab` under `/home/vagrant/cka/`, including `scheduling`, `workloads_advanced`, `storage_classes`,
  `cluster_troubleshooting`, `crds`, `chaos_troubleshooting` (Headless LitmusChaos), `networking` (Services, Ingress,
  Gateway API, NetworkPolicies), `pods`, `deployments`, `volumes` (NFS server export), `user_rbac`, `secrets`,
  `configmaps`, `kustomize`, and `helm` (Metrics Server, Prometheus Operator, NGINX Gateway Fabric, httpbin-go).
- **Caddy Ingress Reverse Proxy (`roles/caddy`)**: Automated `xcaddy` compilation with PowerDNS DNS-01 ACME Let's
  Encrypt support, Garage S3 binary caching (`s3://os76-assets/caddy/...`), and `https-wrench` TLS validation.
- **SOPS & Secrets Management**: Configured Age key encryption workflow (`.sops.yaml`) for transparent Ansible variable
  decryption via `community.sops.sops`.
- **Control Plane Tools**: Automated installation of pinned `etcdctl`/`etcdutl` (`v3.5.16`) and dynamic kube-apiserver
  TLS certificate SAN address discovery.
- **Base OS Updates**: Added automated OS package upgrades during VM provisioning (`Vagrantfile`, `roles/common`).

### Changed

- Upgraded `k9s` to `v0.51.0` with transparent Nord themes for SSH sessions.
- Expanded default preprod inventory to 2 worker nodes (`kube-worker-2` at `192.168.56.22`).
- Rewrote `scripts/sync-kubeconfig.sh` in native Bash/kubectl subcommands, reducing execution time to ~1s.
- Relocated legacy CKA scripts under `/home/vagrant/cka/` directory structure.

### Removed

- Removed root-level `install-kube-metrics.sh` staging in favor of `roles/cka_lab`.

### Fixed

- Fixed LitmusChaos experiment CRDs, RBAC bindings, and containerd runtime socket integration.
- Fixed `sync-kubeconfig.sh` validation for stopped VMs and inventory management network address resolution.
- Fixed kube-apiserver TLS SAN mismatch handling with automatic SAN drift detection and non-destructive certificate
  re-issuance.
- Added automatic cleanup of `admin.conf` and `kubeconfig.preprod` on `make preprod-destroy`.

## [1.2.0] - 2026-09-27

### Added

- **Control Plane Tooling (`roles/control_plane_tools`)**: Automated bootstrap of Helm, `k9s` Debian package, and
  `scripts/install-kube-metrics.sh` for Metrics Server deployment.
- **Kubeconfig Synchronization**: Added `scripts/sync-kubeconfig.sh` helper and `make preprod-sync-kubeconfig` /
  `prod-sync-kubeconfig` targets for non-disruptive local `~/.kube/config` updates.
- **Environment Context Naming**: Configured environment-aware context naming in `group_vars` (`k8s-homelab-preprod`,
  `k8s-homelab`).
- **Script Documentation**: Standardized header docstrings and parameter specs across all `scripts/` helpers.

### Fixed

- Improved `scripts/sync-kubeconfig.sh` with robust `admin.conf` staging, dynamic TLS server address resolution, and
  reachable IP probing.
- Verified Helm GPG key fingerprints to reject untrusted primary keys.

## [1.1.0] - 2026-09-23

### Added

- Added OS76 custom APT repository (`repo.os76.xyz`) and automated `kubectl-netdrill` plugin installation.
- Automated `/etc/crictl.yaml` generation in `containerd` role and `scripts/common.sh`.
- Added `make preprod-provision` and `make preprod-recreate` Vagrant management targets.
- Added `playbook_version` variable and startup version announcement in `playbooks/site.yml`.

### Changed

- Flattened repository layout: moved `Vagrantfile` to `k8s-homelab/` root and unified scripts under `scripts/`.
- Unified Nix development environment into root `shell.nix`.
- Standardized Makefile targets with consistent `preprod-` prefix (`preprod-deploy`, `preprod-cni`, etc.).

### Fixed

- Fixed `kubelet` manifest directory permission error (`0755`) on worker nodes.
- Eliminated `crictl` deprecated endpoint warnings.

### Removed

- Removed redundant `make bootstrap` target in favor of `make preprod-up`.

## [1.0.0] - 2026-09-20

### Added

- Initial release of modular, production-grade Ansible automation for Kubernetes (`kubeadm` + `containerd` + `Cilium`).
- Ansible roles: `common`, `containerd`, `kubernetes_packages`, `control_plane`, `worker`, `cilium`, `upgrade`, `reset`.
- Multi-node preprod virtualization environment using Vagrant + Libvirt (KVM/QEMU).
- CKA training workflows: cluster deployment, rolling upgrade, etcd backup/restore, and cluster reset.
- Automated code quality validation via `yamllint` and `ansible-lint` (`production` profile).
