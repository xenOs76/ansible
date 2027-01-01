# CKNE LLM-Aware Kubernetes Routing (`llm_routing`)

Opt-in lab environment for practicing **Gateway API Inference Extension (GAIE)** and **`llm-d`** inference-aware L7 routing (CKNE LFS2017 — Advanced Traffic Management) on CPU-only `k8s-homelab` clusters.

## Table of Contents

- [1. Context & Architecture](#1-context--architecture)
  - [Request Flow (`ext-proc`)](#request-flow-ext-proc)
- [2. Component Inventory & Pinned Versions](#2-component-inventory--pinned-versions)
- [3. Multi-Topology Deployment Workflow](#3-multi-topology-deployment-workflow)
- [4. Automated & Hands-On Verification](#4-automated--hands-on-verification)
  - [Automated Suite (`test-llm-routing.sh`)](#automated-suite-test-llm-routingsh)
  - [Manual CKNE Inspection Commands](#manual-ckne-inspection-commands)
- [5. Hands-On CKNE Usage Scenario (Quick Manual)](#5-hands-on-ckne-usage-scenario-quick-manual)
- [6. Cleanup](#6-cleanup)

---

## 1. Context & Architecture

Standard L7 load balancers (round-robin, least-connections, consistent hashing) are blind to LLM-specific signals such as **prompt-prefix KV-cache locality** and **token/queue depth**. This lab deploys the Gateway API Inference Extension (`InferencePool` `v1`) alongside **Istio Gateway** (`minimal` profile, no sidecar injection) and **`llm-d`** on top of the existing Cilium CNI:

1. **Cilium CNI & L2 LoadBalancer (unchanged)**: Cilium remains the cluster CNI (`kubeProxyReplacement=true`) and assigns a LoadBalancer VIP from `192.168.56.201/32`–`192.168.56.204/30` to the `inference-gateway` Service. Cilium's existing `cilium-nodeport` `GatewayClass` in `kube-public` is untouched.
1. **Istio Gateway (`istio` `GatewayClass`)**: Installed via `istioctl` (`profile=minimal`, `ENABLE_GATEWAY_API_INFERENCE_EXTENSION=true`) in `istio-system`, natively reconciling `Gateway` → `HTTPRoute` → `InferencePool` (`inference.networking.k8s.io/v1`) and wiring Envoy `ext-proc` to `llm-epp`.
1. **`llm-d` Endpoint Picker (`llm-epp`)**: Evaluates candidate pods in `InferencePool/llm-sim-pool` over Envoy `ext-proc` (`gRPC :9002`) using `prefix-cache-scorer`, `queue-scorer`, and `kv-cache-utilization-scorer`, scraping `/metrics` from the simulator pods.
1. **`llm-d-inference-sim` (`llm-sim`)**: Lightweight CPU-only OpenAI-compliant simulator (`--enable-kvcache`) exposing `/v1/chat/completions`, `/health`, and vLLM-compatible Prometheus `/metrics` (`vllm:prefix_cache_hits_total`, `vllm:kv_cache_usage_perc`) on port `8000`.

![CKNE LLM-Aware Kubernetes Routing Architecture](./images/llm-routing-architecture.jpg)

### Request Flow (`ext-proc`)

```mermaid
sequenceDiagram
    participant Client as Client / test-llm-routing.sh
    participant GW as Istio Gateway (inference-gateway)
    participant EPP as llm-d EPP (llm-epp :9002)
    participant Sim1 as llm-sim pod 1 (:8000)
    participant Sim2 as llm-sim pod 2 (:8000)

    EPP-->>Sim1: Scrape /metrics (KV-cache & queue telemetry)
    EPP-->>Sim2: Scrape /metrics (KV-cache & queue telemetry)
    Client->>GW: POST /v1/chat/completions
    Note over GW: HTTPRoute matches InferencePool/llm-sim-pool
    GW->>EPP: Envoy ext-proc callout (prompt + headers)
    EPP->>EPP: Score prefix-cache affinity & replica load
    EPP-->>GW: Selected endpoint podIP:8000
    GW->>Sim1: Forward request to chosen replica
    Sim1-->>Client: OpenAI-compatible JSON response
```

---

## 2. Component Inventory & Pinned Versions

Configured in [group_vars/all.yml](../group_vars/all.yml) and [roles/llm_routing/defaults/main.yml](../roles/llm_routing/defaults/main.yml):

| Component | Source / Image | Pinned Version | Namespace |
| :--- | :--- | :--- | :--- |
| **GAIE CRDs (`InferencePool`)** | `kubernetes-sigs/gateway-api-inference-extension` | `v1.6.2` | Cluster-scoped |
| **Istio (`istiod` minimal)** | `istio/istio` (`istioctl` `profile=minimal`) | `1.32.2` | `istio-system` |
| **Endpoint Picker (EPP)** | `ghcr.io/llm-d/llm-d-router-endpoint-picker` | `v1.1.0` | `llm-routing-lab` |
| **Inference Simulator** | `ghcr.io/llm-d/llm-d-inference-sim` | `v1.1.0` | `llm-routing-lab` |

---

## 3. Multi-Topology Deployment Workflow

The [llm_routing](../roles/llm_routing/tasks/main.yml) role and [playbooks/llm_routing.yml](../playbooks/llm_routing.yml) target `control_plane[0]` and use soft pod anti-affinity (`preferredDuringSchedulingIgnoredDuringExecution`) with `64Mi` simulator memory requests, so the same lab runs across all three Errant topologies:

- **`default` (`preprod`)**: 1 CP + 2 workers (4 GB RAM each) — spreads `llm-sim` replicas across `kube-worker-1` and `kube-worker-2`.
- **`ha` (`preprod-ha`)**: 3 CPs + 1 worker (2 GB RAM) — runs Helm/`kubectl` tasks once on `control_plane[0]` and co-locates replicas on `kube-worker-1`.
- **`multus` (`preprod-multus`)**: 1 CP + 1 worker (4 GB RAM) + `service-host`.

```bash
cd k8s-homelab

# Deploy on default topology (after make preprod-up && make preprod-deploy)
make preprod-llm-routing

# Or deploy on HA / Multus topologies
make preprod-ha-llm-routing
make preprod-multus-llm-routing
```

---

## 4. Automated & Hands-On Verification

### Automated Suite (`test-llm-routing.sh`)

Run the 4-stage CKNE verification suite from your workstation (uses your active `KUBECONFIG` context):

```bash
cd k8s-homelab
make preprod-llm-routing-test
```

What [scripts/test-llm-routing.sh](../scripts/test-llm-routing.sh) validates:

1. **Basic GAIE Routing**: Resolves the `inference-gateway` LoadBalancer VIP and sends `POST /v1/chat/completions`, asserting HTTP `200`.
1. **KV-Cache / Prefix Affinity**: Sends 6 requests with an identical long system prefix and prints per-pod `vllm:prefix_cache_hits_total` and `vllm:prefix_cache_queries_total` from `/metrics`.
1. **Concurrent Burst Load Balancing**: Fires 8 parallel requests and asserts all return HTTP `200`.
1. **`EndpointPickerFailureMode` (`FailOpen` vs. `FailClose`)**: Scales `deployment/llm-epp` to `0`, verifies requests still succeed under `FailOpen`, patches `InferencePool/llm-sim-pool` to `FailClose` and verifies requests are rejected, then restores `FailOpen` and scales `llm-epp` back to `1`.

### Manual CKNE Inspection Commands

```bash
# Inspect Gateway, HTTPRoute, InferencePool, and pods
kubectl -n llm-routing-lab get gateway,httproute,inferencepool,pods -o wide

# Check HTTPRoute attachment and ResolvedRefs status
kubectl -n llm-routing-lab describe httproute llm-sim-route

# Watch EPP ext-proc routing decisions in JSON logs
kubectl -n llm-routing-lab logs -l app=llm-epp -f

# Inspect simulator KV-cache metrics directly
kubectl -n llm-routing-lab get --raw \
  "/api/v1/namespaces/llm-routing-lab/pods/$(kubectl -n llm-routing-lab get pods -l app=llm-sim -o jsonpath='{.items[0].metadata.name}'):8000/proxy/metrics" \
  | grep '^vllm:'
```

---

## 5. Hands-On CKNE Usage Scenario (Quick Manual)

Use these step-by-step exercises to practice **LFS2017 Advanced Traffic Management** (`Gateway` → `HTTPRoute` → `InferencePool` + Endpoint Picker) interactively on any deployed topology (`preprod`, `preprod-ha`, or `preprod-multus`).

<!-- markdownlint-disable MD033 -->

<details>
<summary>Exercise 1: Inspect the GAIE Control Plane &amp; Envoy ext-proc Wiring</summary>

Verify how Kubernetes Gateway API resources (`Gateway` → `HTTPRoute` → `InferencePool`) translate into Istio's synthesized shadow `Service` and Envoy's `ext_proc` filter configuration.

1. Verify the `Gateway`, `HTTPRoute`, `InferencePool`, and pods in `llm-routing-lab`:

   ```bash
   kubectl -n llm-routing-lab get gateway,httproute,inferencepool,destinationrule,pods -o wide
   ```

1. Confirm `HTTPRoute/llm-sim-route` is attached (`Accepted=True`, `ResolvedRefs=True`) and targets `InferencePool/llm-sim-pool`:

   ```bash
   kubectl -n llm-routing-lab describe httproute llm-sim-route
   ```

1. Inspect the synthesized shadow `Service` created by `istiod` and its `InferencePool` extension labels:

   ```bash
   kubectl -n llm-routing-lab get svc -l istio.io/inferencepool-name=llm-sim-pool --show-labels
   ```

1. Verify that Envoy's route config on `inference-gateway-istio` has `envoy.filters.http.ext_proc` pointing to `outbound|9002||llm-epp.llm-routing-lab.svc.cluster.local`:

   ```bash
   istioctl proxy-config routes deploy/inference-gateway-istio -n llm-routing-lab -o json \
     | grep -i -C 8 -E 'ext_proc|failureModeAllow|llm-epp'
   ```

</details>

<details>
<summary>Exercise 2: Send Inference Requests &amp; Observe KV-Cache Metrics</summary>

Send OpenAI-compatible chat completion requests with a shared prompt prefix through `inference-gateway` and observe how `llm-epp` and `llm-d-inference-sim` report prefix-cache hits in Prometheus metrics and `ext-proc` logs.

1. Export the `Gateway` LoadBalancer VIP:

   ```bash
   export GW_IP=$(kubectl -n llm-routing-lab get gateway inference-gateway -o jsonpath='{.status.addresses[0].value}')
   echo "Gateway VIP: http://${GW_IP}"
   ```

1. Send a repeated prompt prefix 4 times through `inference-gateway`:

   ```bash
   PREFIX="You are a Kubernetes networking specialist preparing for the CKNE exam. Explain InferencePool and KV-cache routing."
   for i in 1 2 3 4; do
     curl -sS -X POST "http://${GW_IP}/v1/chat/completions" \
       -H "Content-Type: application/json" \
       -d "{\"model\":\"Qwen/Qwen3-32B\",\"messages\":[{\"role\":\"user\",\"content\":\"${PREFIX} Q${i}\"}],\"max_tokens\":16}" \
       | head -c 200; echo
   done
   ```

1. Check `vllm:prefix_cache_hits_total` and `vllm:prefix_cache_queries_total` on each `llm-sim` pod:

   ```bash
   for pod in $(kubectl -n llm-routing-lab get pods -l app=llm-sim -o jsonpath='{.items[*].metadata.name}'); do
     echo "=== ${pod} ==="
     kubectl -n llm-routing-lab get --raw "/api/v1/namespaces/llm-routing-lab/pods/${pod}:8000/proxy/metrics" \
       | grep -E '^vllm:(prefix_cache_hits_total|prefix_cache_queries_total|kv_cache_usage_perc)'
   done
   ```

1. Tail `llm-epp` logs while sending requests to observe `ext-proc` activity:

   ```bash
   kubectl -n llm-routing-lab logs -l app=llm-epp -f
   ```

</details>

<details>
<summary>Exercise 3: Practice EndpointPickerFailureMode (FailOpen vs. FailClose)</summary>

Simulate an Endpoint Picker outage (`llm-epp` scaled to `0`) and compare `FailOpen` (fallback load balancing keeps serving) against `FailClose` (Envoy rejects requests to protect overloaded backends).

1. Scale `llm-epp` down to `0` replicas to simulate an Endpoint Picker outage:

   ```bash
   kubectl -n llm-routing-lab scale deployment/llm-epp --replicas=0
   kubectl -n llm-routing-lab wait pod -l app=llm-epp --for=delete --timeout=60s
   ```

1. Under the default `FailOpen`, Envoy falls back to standard load balancing and returns `HTTP 200`:

   ```bash
   curl -s -o /dev/null -w "FailOpen HTTP: %{http_code}\n" \
     -X POST "http://${GW_IP}/v1/chat/completions" \
     -H "Content-Type: application/json" \
     -d '{"model":"Qwen/Qwen3-32B","messages":[{"role":"user","content":"FailOpen test"}],"max_tokens":8}'
   ```

1. Switch `InferencePool/llm-sim-pool` to `FailClose`, wait for the shadow `Service` label to update, and recreate `HTTPRoute` so `istiod` pushes `failureModeAllow: false` to Envoy:

   ```bash
   kubectl -n llm-routing-lab patch inferencepool llm-sim-pool --type=merge \
     -p '{"spec":{"endpointPickerRef":{"failureMode":"FailClose"}}}'
   kubectl -n llm-routing-lab wait svc -l istio.io/inferencepool-name=llm-sim-pool \
     --for=jsonpath='{.metadata.labels.istio\.io/inferencepool-extension-failure-mode}=FailClose' --timeout=30s
   kubectl -n llm-routing-lab get httproute llm-sim-route -o yaml | kubectl replace --force -f -
   ```

1. Re-send the request and verify Envoy now rejects it (`HTTP 500`) to protect overloaded backends:

   ```bash
   curl -s -o /dev/null -w "FailClose HTTP: %{http_code}\n" \
     -X POST "http://${GW_IP}/v1/chat/completions" \
     -H "Content-Type: application/json" \
     -d '{"model":"Qwen/Qwen3-32B","messages":[{"role":"user","content":"FailClose test"}],"max_tokens":8}'
   ```

1. Restore `FailOpen` and bring `llm-epp` back to `1` replica:

   ```bash
   kubectl -n llm-routing-lab patch inferencepool llm-sim-pool --type=merge \
     -p '{"spec":{"endpointPickerRef":{"failureMode":"FailOpen"}}}'
   kubectl -n llm-routing-lab wait svc -l istio.io/inferencepool-name=llm-sim-pool \
     --for=jsonpath='{.metadata.labels.istio\.io/inferencepool-extension-failure-mode}=FailOpen' --timeout=30s
   kubectl -n llm-routing-lab get httproute llm-sim-route -o yaml | kubectl replace --force -f -
   kubectl -n llm-routing-lab scale deployment/llm-epp --replicas=1
   kubectl -n llm-routing-lab rollout status deployment/llm-epp --timeout=120s
   ```

</details>

<details>
<summary>Exercise 4: Break &amp; Fix Drill (ext-proc TLS Handshake Mismatch)</summary>

Reproduce and fix a common `ext-proc` integration failure: `llm-epp` serves self-signed TLS on port `9002`, so removing Istio's `DestinationRule` causes Envoy to send plaintext gRPC and fail with `HTTP 500` even though all pods look healthy.

1. Delete `DestinationRule/llm-epp` so Istio sends plaintext gRPC to `llm-epp:9002` (which serves self-signed TLS):

   ```bash
   kubectl -n llm-routing-lab delete destinationrule llm-epp
   ```

1. Confirm requests fail with `HTTP 500` even though `llm-epp` and `llm-sim` pods are `Running`:

   ```bash
   curl -s -o /dev/null -w "Broken TLS HTTP: %{http_code}\n" \
     -X POST "http://${GW_IP}/v1/chat/completions" \
     -H "Content-Type: application/json" \
     -d '{"model":"Qwen/Qwen3-32B","messages":[{"role":"user","content":"TLS drill"}],"max_tokens":8}'
   ```

1. Restore `DestinationRule/llm-epp` (or re-run `make preprod-llm-routing` / `make preprod-multus-llm-routing`) and verify `HTTP 200` returns:

   ```bash
   cat <<'EOF' | kubectl apply -f -
   apiVersion: networking.istio.io/v1
   kind: DestinationRule
   metadata:
     name: llm-epp
     namespace: llm-routing-lab
   spec:
     host: llm-epp.llm-routing-lab.svc.cluster.local
     trafficPolicy:
       tls:
         mode: SIMPLE
         insecureSkipVerify: true
   EOF
   ```

</details>

<!-- markdownlint-enable MD033 -->

---

## 6. Cleanup

Remove the lab namespace without tearing down the cluster or Istio/GAIE CRDs:

```bash
cd k8s-homelab
make preprod-llm-routing-destroy
```
