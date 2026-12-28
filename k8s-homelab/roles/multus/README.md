# Role: `multus`

Deploys the **Multus CNI** thick plugin (`multus-shim` + `multus-daemon`) on top of an existing primary CNI (Cilium with `cni.exclusive=false`).

## Responsibilities

1. Verifies Cilium is configured with `cni-exclusive=false` in `kube-system/cilium-config` so Cilium does not remove `/etc/cni/net.d/00-multus.conf`.
1. Verifies required reference CNI delegate binaries (`bridge`, `macvlan`, `ipvlan`, `host-local`, `bandwidth`, `tuning`) exist in `/opt/cni/bin` across all `k8s_cluster` nodes.
1. Applies the pinned upstream `multus-daemonset-thick.yml` manifest (`multus_version: v4.2.4`).
1. Waits for `daemonset/kube-multus-ds` in `kube-system` and confirms `/etc/cni/net.d/00-multus.conf` on every cluster node.

> **Note:** This role intentionally leaves `NetworkAttachmentDefinition` creation to the user as hands-on CKNE exercises.
