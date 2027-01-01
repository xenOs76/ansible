#!/usr/bin/env bash
# ==============================================================================
# Script: test-llm-routing.sh
# Purpose: Verify CKNE Gateway API Inference Extension (GAIE) + llm-d EPP +
#          llm-d-inference-sim routing behaviors against the inference-gateway.
#
# Scenarios tested:
#   1. Basic GAIE routing (Gateway -> HTTPRoute -> InferencePool -> EPP -> Sim)
#   2. KV-cache / prompt-prefix affinity (vllm:prefix_cache_hits_total)
#   3. Concurrent burst load balancing
#   4. EndpointPickerFailureMode (FailOpen vs FailClose)
# ==============================================================================
set -euo pipefail

NAMESPACE="${LLM_ROUTING_NAMESPACE:-llm-routing-lab}"
GATEWAY_NAME="${LLM_ROUTING_GATEWAY:-inference-gateway}"
POOL_NAME="${LLM_ROUTING_POOL:-llm-sim-pool}"
MODEL_NAME="${LLM_ROUTING_MODEL:-Qwen/Qwen3-32B}"
SIM_PORT="${LLM_ROUTING_SIM_PORT:-8000}"

if ! command -v kubectl >/dev/null 2>&1; then
  echo "Error: kubectl is required in PATH." >&2
  exit 1
fi

if ! command -v curl >/dev/null 2>&1; then
  echo "Error: curl is required in PATH." >&2
  exit 1
fi

echo "=== [test-llm-routing.sh] Verifying CKNE LLM-Aware Routing in '${NAMESPACE}' ==="

# 1. Resolve Gateway endpoint (LoadBalancer IP)
GW_IP="$(kubectl get gateway "${GATEWAY_NAME}" -n "${NAMESPACE}" -o jsonpath='{.status.addresses[0].value}' 2>/dev/null || true)"
if [ -z "${GW_IP}" ]; then
  echo "Error: Gateway '${GATEWAY_NAME}' in '${NAMESPACE}' has no programmed address." >&2
  kubectl get gateway,httproute,inferencepool -n "${NAMESPACE}" >&2 || true
  exit 1
fi
BASE_URL="http://${GW_IP}"
echo "==> Gateway endpoint: ${BASE_URL}"

send_completion() {
  local prompt="$1"
  local max_tokens="${2:-16}"
  curl -sS -o /tmp/llm_resp.json -w "%{http_code}" \
    -X POST "${BASE_URL}/v1/chat/completions" \
    -H "Content-Type: application/json" \
    -d "{\"model\":\"${MODEL_NAME}\",\"messages\":[{\"role\":\"user\",\"content\":\"${prompt}\"}],\"max_tokens\":${max_tokens}}"
}

# Scenario 1: Basic GAIE Routing
echo ""
echo "==> [1/4] Basic GAIE routing (POST /v1/chat/completions)..."
STATUS="$(send_completion "Explain Kubernetes InferencePool in one sentence." 16)"
if [ "${STATUS}" != "200" ]; then
  echo "Error: Expected HTTP 200, got ${STATUS}" >&2
  cat /tmp/llm_resp.json >&2 || true
  kubectl -n "${NAMESPACE}" logs -l app=llm-epp --tail=20 >&2 || true
  exit 1
fi
echo "    ✔ HTTP 200 OK via Gateway -> HTTPRoute -> InferencePool"

# Scenario 2: KV-Cache / Prefix Affinity
echo ""
echo "==> [2/4] Prefix / KV-cache affinity (6 repeated long-prefix requests)..."
LONG_PREFIX="You are a Kubernetes networking specialist preparing for the CKNE exam. Explain Gateway API Inference Extension, InferencePool, Endpoint Picker, and KV-cache locality in detail for cluster operators."
for i in 1 2 3 4 5 6; do
  STATUS="$(send_completion "${LONG_PREFIX} Question ${i}." 8)"
  if [ "${STATUS}" != "200" ]; then
    echo "Error: Prefix request ${i} failed with HTTP ${STATUS}" >&2
    exit 1
  fi
done

echo "    Simulator pod prefix cache metrics:"
PODS="$(kubectl get pods -n "${NAMESPACE}" -l app=llm-sim -o jsonpath='{.items[*].metadata.name}')"
for pod in ${PODS}; do
  HITS="$(kubectl get --raw "/api/v1/namespaces/${NAMESPACE}/pods/${pod}:${SIM_PORT}/proxy/metrics" 2>/dev/null \
    | awk '/^vllm:prefix_cache_hits_total/{print $2}' | head -n 1 || true)"
  QUERIES="$(kubectl get --raw "/api/v1/namespaces/${NAMESPACE}/pods/${pod}:${SIM_PORT}/proxy/metrics" 2>/dev/null \
    | awk '/^vllm:prefix_cache_queries_total/{print $2}' | head -n 1 || true)"
  echo "      - ${pod}: prefix_cache_hits_total=${HITS:-0}, prefix_cache_queries_total=${QUERIES:-0}"
done

# Scenario 3: Concurrent Burst Load Balancing
echo ""
echo "==> [3/4] Concurrent burst load balancing (8 parallel requests)..."
PIDS=()
FAIL_FILE="$(mktemp)"
rm -f "${FAIL_FILE}"
for i in $(seq 1 8); do
  (
    code="$(curl -sS -o /dev/null -w "%{http_code}" \
      -X POST "${BASE_URL}/v1/chat/completions" \
      -H "Content-Type: application/json" \
      -d "{\"model\":\"${MODEL_NAME}\",\"messages\":[{\"role\":\"user\",\"content\":\"Burst request ${i}\"}],\"max_tokens\":16}")"
    if [ "${code}" != "200" ]; then
      echo "${code}" >> "${FAIL_FILE}"
    fi
  ) &
  PIDS+=("$!")
done
for pid in "${PIDS[@]}"; do
  wait "${pid}"
done
if [ -s "${FAIL_FILE}" ]; then
  echo "Error: One or more burst requests failed: $(cat "${FAIL_FILE}")" >&2
  rm -f "${FAIL_FILE}"
  exit 1
fi
rm -f "${FAIL_FILE}"
echo "    ✔ All 8 concurrent requests returned HTTP 200"

# Scenario 4: EndpointPickerFailureMode (FailOpen vs FailClose)
echo ""
echo "==> [4/4] Testing EndpointPickerFailureMode (FailOpen vs FailClose)..."
set_failure_mode() {
  local mode="$1"
  kubectl patch inferencepool "${POOL_NAME}" -n "${NAMESPACE}" --type=merge \
    -p "{\"spec\":{\"endpointPickerRef\":{\"failureMode\":\"${mode}\"}}}" >/dev/null
  kubectl wait svc -n "${NAMESPACE}" -l "istio.io/inferencepool-name=${POOL_NAME}" \
    --for="jsonpath={.metadata.labels.istio\.io/inferencepool-extension-failure-mode}=${mode}" \
    --timeout=30s >/dev/null
  # Delete and recreate HTTPRoute so istiod's krt cache emits updated VirtualService.Extra (FailureModeAllow)
  kubectl -n "${NAMESPACE}" get httproute llm-sim-route -o yaml \
    | kubectl replace --force -f - >/dev/null
}

restore_epp() {
  set_failure_mode "FailOpen" >/dev/null 2>&1 || true
  kubectl scale deployment/llm-epp -n "${NAMESPACE}" --replicas=1 >/dev/null 2>&1 || true
  kubectl rollout status deployment/llm-epp -n "${NAMESPACE}" --timeout=120s >/dev/null 2>&1 || true
}
trap restore_epp EXIT

set_failure_mode "FailOpen"
kubectl scale deployment/llm-epp -n "${NAMESPACE}" --replicas=0 >/dev/null
kubectl wait pod -n "${NAMESPACE}" -l app=llm-epp --for=delete --timeout=60s >/dev/null 2>&1 || sleep 5

STATUS_OPEN="500"
for _ in $(seq 1 10); do
  STATUS_OPEN="$(send_completion "FailOpen check" 8 || true)"
  if [ "${STATUS_OPEN}" = "200" ]; then
    break
  fi
  sleep 2
done
echo "    - EPP=0, failureMode=FailOpen  -> HTTP ${STATUS_OPEN}"
if [ "${STATUS_OPEN}" != "200" ]; then
  echo "Error: Expected HTTP 200 under FailOpen when EPP is down, got ${STATUS_OPEN}" >&2
  exit 1
fi

set_failure_mode "FailClose"

STATUS_CLOSE="200"
for _ in $(seq 1 10); do
  sleep 2
  STATUS_CLOSE="$(send_completion "FailClose check" 8 || true)"
  if [ "${STATUS_CLOSE}" != "200" ]; then
    break
  fi
done
echo "    - EPP=0, failureMode=FailClose -> HTTP ${STATUS_CLOSE}"
if [ "${STATUS_CLOSE}" = "200" ]; then
  echo "Error: Expected non-200 rejection under FailClose when EPP is down, got 200" >&2
  kubectl -n "${NAMESPACE}" get inferencepool "${POOL_NAME}" -o jsonpath='{.spec.endpointPickerRef}'; echo >&2
  kubectl -n "${NAMESPACE}" get svc -l "istio.io/inferencepool-name=${POOL_NAME}" --show-labels >&2 || true
  if command -v istioctl >/dev/null 2>&1; then
    istioctl proxy-config routes deploy/inference-gateway-istio -n "${NAMESPACE}" -o json | grep -i -C 2 "failureModeAllow" >&2 || true
  fi
  exit 1
fi

restore_epp
trap - EXIT
echo "    ✔ FailOpen/FailClose behavior verified and EPP restored"

echo ""
echo "=== All CKNE LLM-aware routing checks passed ==="
