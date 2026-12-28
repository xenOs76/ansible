#!/usr/bin/env bash
# ==============================================================================
# Script: cni-enable-ingress-gateway.sh
# Purpose: Enable or upgrade Cilium's native Ingress Controller and Gateway API
#          controller in-place on an already-running Kubernetes cluster.
#
# Context:
#   Can be executed on 'kube-control-plane' or from any workstation with
#   valid KUBECONFIG, 'cilium', and 'kubectl' installed.
#   Does not reset the cluster, drain nodes, or drop pod-to-pod networking.
#
# Usage:
#   /home/vagrant/cni-enable-ingress-gateway.sh
#   # Or directly from the repo:
#   ./scripts/cni-enable-ingress-gateway.sh
#
# Ports Configured:
#   - Ingress: NodePort 31080 (HTTP) & 31443 (HTTPS)
#   - Gateway API: hostNetwork 30080 (HTTP) & 30443 (HTTPS) via shared-gateway
#                  in kube-public (accessible from all namespaces)
# ==============================================================================
set -euo pipefail

echo "=== [cni-enable-ingress-gateway.sh] In-Place Cilium Ingress & Gateway API Enablement ==="

# Validate prerequisites
if ! command -v cilium >/dev/null 2>&1; then
  echo "Error: cilium CLI is not installed or not in PATH." >&2
  exit 1
fi

if ! command -v kubectl >/dev/null 2>&1; then
  echo "Error: kubectl CLI is not installed or not in PATH." >&2
  exit 1
fi

if [ -z "${KUBECONFIG:-}" ] && [ -f /etc/kubernetes/admin.conf ] && [ ! -f "${HOME}/.kube/config" ]; then
  export KUBECONFIG=/etc/kubernetes/admin.conf
fi

CILIUM_CHART_VERSION="${CILIUM_CHART_VERSION:-1.20.4}"
GATEWAY_API_CRD_VERSION="${GATEWAY_API_CRD_VERSION:-v1.6.3}"
INGRESS_HTTP_PORT="${INGRESS_HTTP_PORT:-31080}"
INGRESS_HTTPS_PORT="${INGRESS_HTTPS_PORT:-31443}"
GATEWAY_HOST_NETWORK="${GATEWAY_HOST_NETWORK:-false}"
GATEWAY_HTTP_PORT="${GATEWAY_HTTP_PORT:-30080}"
GATEWAY_HTTPS_PORT="${GATEWAY_HTTPS_PORT:-30443}"
GATEWAY_SHARED_NAME="${GATEWAY_SHARED_NAME:-shared-gateway}"
GATEWAY_SHARED_NAMESPACE="${GATEWAY_SHARED_NAMESPACE:-kube-public}"
GATEWAY_SHARED_TLS_SECRET="${GATEWAY_SHARED_TLS_SECRET:-shared-gateway-tls}"
GATEWAY_SHARED_TLS_CN="${GATEWAY_SHARED_TLS_CN:-*.k8s.os76.xyz}"
GATEWAY_SHARED_TLS_SAN="${GATEWAY_SHARED_TLS_SAN:-DNS:*.k8s.os76.xyz,DNS:*.k8s-pre.os76.xyz,DNS:*.example.local,DNS:localhost}"

# 1. Apply Gateway API standard and experimental CRDs
echo "==> [1/5] Ensuring Gateway API CRDs (${GATEWAY_API_CRD_VERSION}) are applied..."
kubectl apply --server-side --force-conflicts -f \
  "https://github.com/kubernetes-sigs/gateway-api/releases/download/${GATEWAY_API_CRD_VERSION}/experimental-install.yaml"

# 2. Upgrade Cilium deployment in-place
echo "==> [2/5] Upgrading Cilium (${CILIUM_CHART_VERSION}) with Ingress and Gateway API enabled..."
cilium upgrade \
  --version "${CILIUM_CHART_VERSION}" \
  --reset-then-reuse-values \
  --set ingressController.enabled=true \
  --set ingressController.default=true \
  --set ingressController.loadbalancerMode=shared \
  --set ingressController.service.type=NodePort \
  --set ingressController.service.insecureNodePort="${INGRESS_HTTP_PORT}" \
  --set ingressController.service.secureNodePort="${INGRESS_HTTPS_PORT}" \
  --set gatewayAPI.enabled=true \
  --set gatewayAPI.hostNetwork.enabled="${GATEWAY_HOST_NETWORK}"

# 3. Wait for Cilium deployment rollout
echo "==> [3/5] Waiting for Cilium deployment and operator to stabilize..."
cilium status --wait

# 4. Deploy Cilium NodePort GatewayClass and GatewayClassConfig
echo "==> [4/5] Configuring Cilium NodePort GatewayClass (cilium-nodeport)..."
cat << 'EOF' | kubectl apply -f -
---
apiVersion: cilium.io/v2alpha1
kind: CiliumGatewayClassConfig
metadata:
  name: cilium-nodeport
  namespace: kube-system
  labels:
    app.kubernetes.io/part-of: cilium
spec:
  service:
    type: NodePort
---
apiVersion: gateway.networking.k8s.io/v1
kind: GatewayClass
metadata:
  name: cilium-nodeport
  labels:
    app.kubernetes.io/part-of: cilium
spec:
  controllerName: io.cilium/gateway-controller
  description: "Cilium GatewayClass configured for NodePort service exposure"
  parametersRef:
    group: cilium.io
    kind: CiliumGatewayClassConfig
    name: cilium-nodeport
    namespace: kube-system
EOF

# 5. Deploy shared Gateway in kube-public with default TLS certificate
echo "==> [5/5] Configuring shared Gateway (${GATEWAY_SHARED_NAME}) in ${GATEWAY_SHARED_NAMESPACE}..."
if ! kubectl get secret "${GATEWAY_SHARED_TLS_SECRET}" -n "${GATEWAY_SHARED_NAMESPACE}" >/dev/null 2>&1; then
  echo "    Generating default self-signed TLS certificate (${GATEWAY_SHARED_TLS_SECRET})..."
  TLS_TMP_DIR="$(mktemp -d)"
  trap 'rm -rf "${TLS_TMP_DIR:-}"' EXIT
  openssl req -x509 -nodes -days 3650 -newkey rsa:2048 \
    -keyout "${TLS_TMP_DIR}/tls.key" \
    -out "${TLS_TMP_DIR}/tls.crt" \
    -subj "/CN=${GATEWAY_SHARED_TLS_CN}" \
    -addext "subjectAltName=${GATEWAY_SHARED_TLS_SAN}" >/dev/null 2>&1
  kubectl create secret tls "${GATEWAY_SHARED_TLS_SECRET}" \
    -n "${GATEWAY_SHARED_NAMESPACE}" \
    --cert="${TLS_TMP_DIR}/tls.crt" \
    --key="${TLS_TMP_DIR}/tls.key"
fi

cat << EOF | kubectl apply -f -
---
apiVersion: gateway.networking.k8s.io/v1
kind: Gateway
metadata:
  name: ${GATEWAY_SHARED_NAME}
  namespace: ${GATEWAY_SHARED_NAMESPACE}
  labels:
    app.kubernetes.io/part-of: cilium
spec:
  gatewayClassName: cilium
  listeners:
    - name: http
      protocol: HTTP
      port: ${GATEWAY_HTTP_PORT}
      allowedRoutes:
        namespaces:
          from: All
    - name: https
      protocol: HTTPS
      port: ${GATEWAY_HTTPS_PORT}
      allowedRoutes:
        namespaces:
          from: All
      tls:
        mode: Terminate
        certificateRefs:
          - name: ${GATEWAY_SHARED_TLS_SECRET}
EOF

echo "=== [cni-enable-ingress-gateway.sh] Cilium dual controller configuration active ==="
echo "Active IngressClasses:"
kubectl get ingressclasses
echo "Active GatewayClasses:"
kubectl get gatewayclasses
echo "Shared Gateway:"
kubectl get gateway "${GATEWAY_SHARED_NAME}" -n "${GATEWAY_SHARED_NAMESPACE}"
