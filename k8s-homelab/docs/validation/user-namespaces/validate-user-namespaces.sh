#!/usr/bin/env bash
# ==============================================================================
# Script: validate-user-namespaces.sh
# Purpose: End-to-end validation of Kubernetes User Namespaces (hostUsers: false)
#          and SupplementalGroupsPolicy (Strict) on preprod or prod clusters.
#
# Usage:
#   ./validate-user-namespaces.sh
#   KUBECTL="kubectl --context=k8s-homelab-preprod" ./validate-user-namespaces.sh
#   KEEP_NAMESPACE=true ./validate-user-namespaces.sh
# ==============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
NAMESPACE="${NAMESPACE:-userns-validation}"
KEEP_NAMESPACE="${KEEP_NAMESPACE:-false}"
TIMEOUT="${TIMEOUT:-90s}"

# Allow passing kubectl with flags via KUBECTL env var (e.g., "kubectl --context=...")
read -r -a KUBECTL_CMD <<< "${KUBECTL:-kubectl}"

FAILURES=0

pass() { printf '\033[0;32m[PASS]\033[0m %s\n' "$*"; }
fail() { printf '\033[0;31m[FAIL]\033[0m %s\n' "$*"; FAILURES=$((FAILURES + 1)); }
info() { printf '\033[0;34m[INFO]\033[0m %s\n' "$*"; }

# shellcheck disable=SC2329 # Invoked indirectly via EXIT trap
cleanup() {
  if [[ "${KEEP_NAMESPACE}" != "true" ]]; then
    info "Cleaning up namespace '${NAMESPACE}'..."
    "${KUBECTL_CMD[@]}" delete namespace "${NAMESPACE}" --ignore-not-found=true --wait=false >/dev/null 2>&1 || true
  else
    info "KEEP_NAMESPACE=true; leaving namespace '${NAMESPACE}' intact for inspection."
  fi
}
trap cleanup EXIT

echo "=== Kubernetes User Namespaces Validation Suite ==="

# ------------------------------------------------------------------------------
# 1. Verify Node RuntimeHandler Capabilities
# ------------------------------------------------------------------------------
info "[1/5] Checking node status.runtimeHandlers for userNamespaces=true..."
NODE_NAMES="$("${KUBECTL_CMD[@]}" get nodes -o jsonpath='{.items[*].metadata.name}')"
if [[ -z "${NODE_NAMES}" ]]; then
  fail "No cluster nodes returned by kubectl"
else
  for node in ${NODE_NAMES}; do
    USERNS_CAP="$("${KUBECTL_CMD[@]}" get node "${node}" -o jsonpath='{.status.runtimeHandlers[?(@.features.userNamespaces==true)].name}' 2>/dev/null || true)"
    if [[ -n "${USERNS_CAP}" ]]; then
      pass "Node '${node}' reports userNamespaces=true (handlers: ${USERNS_CAP})"
    else
      fail "Node '${node}' does NOT report any runtimeHandler with features.userNamespaces=true"
    fi
  done
fi

# ------------------------------------------------------------------------------
# 2. Prepare Isolated Validation Namespace
# ------------------------------------------------------------------------------
info "[2/5] Preparing namespace '${NAMESPACE}'..."
"${KUBECTL_CMD[@]}" create namespace "${NAMESPACE}" --dry-run=client -o yaml | "${KUBECTL_CMD[@]}" apply -f - >/dev/null

# ------------------------------------------------------------------------------
# 3. Positive Test 1: CKS-28 Parity Pod (hostUsers: false + Strict + Hardened)
# ------------------------------------------------------------------------------
info "[3/5] Deploying CKS-28 parity Pod (01-cks28-userns-pod.yaml)..."
"${KUBECTL_CMD[@]}" -n "${NAMESPACE}" delete pod userns-cks28-test --ignore-not-found=true --wait=true >/dev/null 2>&1 || true
"${KUBECTL_CMD[@]}" apply -n "${NAMESPACE}" -f "${SCRIPT_DIR}/01-cks28-userns-pod.yaml" >/dev/null

if "${KUBECTL_CMD[@]}" -n "${NAMESPACE}" wait --for=condition=Ready pod/userns-cks28-test --timeout="${TIMEOUT}" >/dev/null 2>&1; then
  pass "Pod 'userns-cks28-test' reached Ready state"

  UID_MAP="$("${KUBECTL_CMD[@]}" -n "${NAMESPACE}" exec userns-cks28-test -- cat /proc/self/uid_map 2>/dev/null || true)"
  # Expected format: "<container_id> <host_id> <range>", where host_id >= 65536 (not 0)
  HOST_UID_START="$(awk 'NR==1 {print $2}' <<< "${UID_MAP}")"
  if [[ -n "${HOST_UID_START}" && "${HOST_UID_START}" -ge 65536 ]]; then
    pass "Container UID 0 maps to unprivileged host UID ${HOST_UID_START} (/proc/self/uid_map: ${UID_MAP})"
  else
    fail "Expected unprivileged host UID >= 65536 in /proc/self/uid_map (got: '${UID_MAP}')"
  fi

  SUPP_POLICY="$("${KUBECTL_CMD[@]}" -n "${NAMESPACE}" get pod userns-cks28-test -o jsonpath='{.spec.securityContext.supplementalGroupsPolicy}')"
  if [[ "${SUPP_POLICY}" == "Strict" ]]; then
    pass "Pod enforces supplementalGroupsPolicy=Strict"
  else
    fail "Expected supplementalGroupsPolicy=Strict (got: '${SUPP_POLICY}')"
  fi
else
  fail "Pod 'userns-cks28-test' did not become Ready within ${TIMEOUT}"
  "${KUBECTL_CMD[@]}" -n "${NAMESPACE}" describe pod userns-cks28-test || true
fi

# ------------------------------------------------------------------------------
# 4. Positive Test 2: tmpfs / ConfigMap / Memory emptyDir idmap Mounts
# ------------------------------------------------------------------------------
info "[4/5] Deploying idmap volume mount Pod (02-userns-volumes-pod.yaml)..."
"${KUBECTL_CMD[@]}" -n "${NAMESPACE}" delete pod userns-volumes-test --ignore-not-found=true --wait=true >/dev/null 2>&1 || true
"${KUBECTL_CMD[@]}" apply -n "${NAMESPACE}" -f "${SCRIPT_DIR}/02-userns-volumes-pod.yaml" >/dev/null

if "${KUBECTL_CMD[@]}" -n "${NAMESPACE}" wait --for=condition=Ready pod/userns-volumes-test --timeout="${TIMEOUT}" >/dev/null 2>&1; then
  pass "Pod 'userns-volumes-test' reached Ready state (tmpfs/ConfigMap/emptyDir idmap mounts working)"

  PROBE_OUT="$("${KUBECTL_CMD[@]}" -n "${NAMESPACE}" exec userns-volumes-test -- sh -c 'cat /config/check.txt && cat /work/probe' 2>/dev/null || true)"
  if grep -q "idmap-mount-ok" <<< "${PROBE_OUT}" && grep -q "writable" <<< "${PROBE_OUT}"; then
    pass "Mounted ConfigMap and writable Memory emptyDir verified inside user namespace"
  else
    fail "Volume mount verification failed (output: '${PROBE_OUT}')"
  fi

  GROUPS_OUT="$("${KUBECTL_CMD[@]}" -n "${NAMESPACE}" exec userns-volumes-test -- id -G 2>/dev/null || true)"
  if [[ "${GROUPS_OUT}" == "1000 2000" || "${GROUPS_OUT}" == "1000" ]]; then
    pass "Strict supplemental groups verified (id -G: '${GROUPS_OUT}')"
  else
    fail "Unexpected supplemental groups under Strict policy (id -G: '${GROUPS_OUT}')"
  fi
else
  fail "Pod 'userns-volumes-test' did not become Ready within ${TIMEOUT}"
  "${KUBECTL_CMD[@]}" -n "${NAMESPACE}" describe pod userns-volumes-test || true
fi

# ------------------------------------------------------------------------------
# 5. Negative Test: hostUsers: false + hostNetwork: true Must Be Rejected
# ------------------------------------------------------------------------------
info "[5/5] Verifying API rejection of hostUsers=false + hostNetwork=true (03-negative-hostnetwork-pod.yaml)..."
if "${KUBECTL_CMD[@]}" apply -n "${NAMESPACE}" -f "${SCRIPT_DIR}/03-negative-hostnetwork-pod.yaml" >/dev/null 2>&1; then
  fail "API server unexpectedly accepted hostUsers=false combined with hostNetwork=true"
else
  pass "API server correctly rejected hostUsers=false combined with hostNetwork=true"
fi

echo ""
if [[ "${FAILURES}" -eq 0 ]]; then
  echo "=== ALL USER NAMESPACES VALIDATION CHECKS PASSED ==="
  exit 0
else
  echo "=== USER NAMESPACES VALIDATION FAILED (${FAILURES} failure(s)) ==="
  exit 1
fi
