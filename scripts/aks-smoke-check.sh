#!/usr/bin/env bash
# Post-deploy / post-cutover AKS baseline verification script.
# Uses an isolated temporary KUBECONFIG so operator or CI runner configs are untouched.

set -euo pipefail

RESOURCE_GROUP=""
CLUSTER_NAME=""
PROBE_URL=""

usage() {
  cat <<EOF
Usage: $(basename "$0") --resource-group <rg> --cluster-name <aks> [--probe-url <https://...>]
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    -g|--resource-group) RESOURCE_GROUP="$2"; shift 2 ;;
    -n|--cluster-name)   CLUSTER_NAME="$2"; shift 2 ;;
    --probe-url)         PROBE_URL="$2"; shift 2 ;;
    -h|--help)           usage; exit 0 ;;
    *) echo "Unknown argument: $1" >&2; usage; exit 2 ;;
  esac
done

if [[ -z "$RESOURCE_GROUP" || -z "$CLUSTER_NAME" ]]; then
  echo "ERROR: --resource-group and --cluster-name are required." >&2
  usage
  exit 2
fi

TMP_KUBECONFIG=$(mktemp)
trap 'rm -f "$TMP_KUBECONFIG"' EXIT
export KUBECONFIG="$TMP_KUBECONFIG"

echo "[1/5] Fetching AKS credentials (Entra ID / Azure CLI) for $CLUSTER_NAME..."
az aks get-credentials \
  --resource-group "$RESOURCE_GROUP" \
  --name "$CLUSTER_NAME" \
  --file "$TMP_KUBECONFIG" \
  --overwrite-existing >/dev/null

if command -v kubelogin >/dev/null 2>&1; then
  kubelogin convert-kubeconfig -l azurecli
fi

echo "[2/5] Checking AKS node readiness..."
NOT_READY_NODES=$(kubectl get nodes --no-headers | awk '$2 != "Ready" {print $1}')
if [[ -n "$NOT_READY_NODES" ]]; then
  echo "[FAIL] Nodes not Ready:" >&2
  echo "$NOT_READY_NODES" >&2
  kubectl get nodes -o wide
  exit 1
fi
kubectl get nodes -o wide

echo "[3/5] Checking kube-system core pods..."
UNHEALTHY_PODS=$(kubectl get pods -n kube-system --no-headers | awk '$3 != "Running" && $3 != "Completed" {print $1, $3}')
if [[ -n "$UNHEALTHY_PODS" ]]; then
  echo "[FAIL] Unhealthy pods in kube-system:" >&2
  echo "$UNHEALTHY_PODS" >&2
  exit 1
fi

echo "[4/5] Verifying CoreDNS endpoints and managed CSI StorageClass..."
COREDNS_ENDPOINTS=$(kubectl get endpoints -n kube-system kube-dns -o jsonpath='{.subsets[*].addresses[*].ip}')
if [[ -z "$COREDNS_ENDPOINTS" ]]; then
  echo "[FAIL] CoreDNS service kube-dns has no ready endpoints." >&2
  exit 1
fi
echo "[PASS] CoreDNS endpoints: $COREDNS_ENDPOINTS"

if kubectl get storageclass managed-csi >/dev/null 2>&1; then
  echo "[PASS] StorageClass 'managed-csi' present."
else
  echo "[WARN] StorageClass 'managed-csi' not found."
fi

if [[ -n "$PROBE_URL" ]]; then
  echo "[5/5] Probing workload endpoint: $PROBE_URL"
  HTTP_CODE=$(curl -sS -o /dev/null -w "%{http_code}" --max-time 5 "$PROBE_URL")
  if [[ "$HTTP_CODE" -ge 200 && "$HTTP_CODE" -lt 400 ]]; then
    echo "[PASS] Endpoint returned HTTP $HTTP_CODE"
  else
    echo "[FAIL] Endpoint probe returned HTTP $HTTP_CODE" >&2
    exit 1
  fi
else
  echo "[5/5] No --probe-url supplied; skipping HTTP endpoint probe."
fi

echo "[PASS] AKS smoke check completed cleanly for $CLUSTER_NAME."
