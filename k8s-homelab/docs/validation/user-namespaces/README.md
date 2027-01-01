# User Namespaces Validation Samples

Validation manifests and runner script for verifying Kubernetes User Namespaces (`spec.hostUsers: false`) and strict supplemental group isolation (`supplementalGroupsPolicy: Strict`) on both **preprod** (CKS lab) and **production** clusters.

See the implementation plan in [`docs/plans/plan_user_namespaces.md`](../../plans/plan_user_namespaces.md).

## Included Files

| File | Type | What It Validates |
| :--- | :--- | :--- |
| [`01-cks28-userns-pod.yaml`](./01-cks28-userns-pod.yaml) | Positive | CKS-28 parity Pod: `hostUsers: false`, `supplementalGroupsPolicy: Strict`, `seccompProfile: RuntimeDefault`, `allowPrivilegeEscalation: false`, `readOnlyRootFilesystem: true`, `capabilities.drop: [ALL]`. |
| [`02-userns-volumes-pod.yaml`](./02-userns-volumes-pod.yaml) | Positive | Exercises Linux kernel `>= 6.3` `tmpfs` idmap mounts (`ConfigMap`, ServiceAccount projected volume, writable `Memory` `emptyDir`) with `runAsNonRoot: true`, `runAsUser: 1000`, `fsGroup: 2000`, and `supplementalGroupsPolicy: Strict`. |
| [`03-negative-hostnetwork-pod.yaml`](./03-negative-hostnetwork-pod.yaml) | Negative | Combines `hostUsers: false` with `hostNetwork: true`; must be rejected by `kube-apiserver`. |
| [`validate-user-namespaces.sh`](./validate-user-namespaces.sh) | Runner | Checks node `status.runtimeHandlers` for `features.userNamespaces: true`, runs all three tests in an isolated `userns-validation` namespace, verifies `/proc/self/uid_map` remapping (`host_uid >= 65536`), and cleans up automatically. |

## Usage

```bash
# Run against the current kubectl context
./k8s-homelab/docs/validation/user-namespaces/validate-user-namespaces.sh

# Run against a specific kubeconfig context (preprod or prod)
KUBECTL="kubectl --context=k8s-homelab-preprod" \
  ./k8s-homelab/docs/validation/user-namespaces/validate-user-namespaces.sh

# Keep the validation namespace after completion for manual inspection
KEEP_NAMESPACE=true \
  ./k8s-homelab/docs/validation/user-namespaces/validate-user-namespaces.sh
```

## Expected Output

1. Every cluster node reports `features.userNamespaces: true` under `status.runtimeHandlers`.
1. `userns-cks28-test` reaches `Ready` and `/proc/self/uid_map` maps container UID `0` to an unprivileged host UID `>= 65536` (expected `>= 1048576` once `/etc/subuid` is configured for `kubelet`).
1. `userns-volumes-test` reaches `Ready`, reads `/config/check.txt`, writes `/work/probe`, and reports only the explicit groups (`1000 2000`) under `id -G`.
1. `userns-negative-hostnetwork` is rejected at admission time by `kube-apiserver`.
