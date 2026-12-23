#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
source "$SCRIPT_DIR/scripts/lib/tenant.sh"
CLUSTER_NAME="multi-tenant-demo"
KUBECONFIG="$SCRIPT_DIR/.kind-kubeconfig"
ARGOCD_MANIFEST="https://raw.githubusercontent.com/argoproj/argo-cd/stable/manifests/install.yaml"

export KUBECONFIG

for command in kind kubectl vcluster jq; do
  if ! command -v "$command" >/dev/null 2>&1; then
    printf 'Required command not found: %s\n' "$command" >&2
    exit 1
  fi
done

tenant_a_kubeconfig="$(mktemp)"
tenant_b_kubeconfig="$(mktemp)"
trap 'rm -f "$tenant_a_kubeconfig" "$tenant_b_kubeconfig"' EXIT

existing_clusters="$(kind get clusters)"
if grep -Fxq "$CLUSTER_NAME" <<< "$existing_clusters"; then
  printf 'Reusing existing Kind cluster "%s".\n' "$CLUSTER_NAME"
  kind export kubeconfig \
    --name "$CLUSTER_NAME" \
    --kubeconfig "$KUBECONFIG"
else
  kind create cluster \
    --name "$CLUSTER_NAME" \
    --config "$SCRIPT_DIR/kind-config.yaml" \
    --kubeconfig "$KUBECONFIG" \
    --wait 120s
fi

kubectl create namespace argocd --dry-run=client -o yaml | kubectl apply -f -
kubectl apply \
  --server-side \
  --force-conflicts \
  --field-manager=kind-demo-bootstrap \
  -n argocd \
  -f "$ARGOCD_MANIFEST"
kubectl wait --namespace argocd \
  --for=condition=Available deployment \
  --all \
  --timeout=300s

existing_vclusters="$(vcluster list --output json)"
for tenant in tenant-a tenant-b; do
  if jq -e --arg tenant "$tenant" \
    '.[] | select(.Name == $tenant and .Namespace == $tenant)' \
    <<< "$existing_vclusters" >/dev/null; then
    printf 'Reusing existing vCluster "%s".\n' "$tenant"
  else
    vcluster create "$tenant" \
      --namespace "$tenant" \
      --driver helm \
      --connect=false
  fi
done

register_tenant_cluster tenant-a "$tenant_a_kubeconfig"
register_tenant_cluster tenant-b "$tenant_b_kubeconfig"
apply_tenant_project tenant-a
apply_tenant_project tenant-b
kubectl -n argocd delete applications \
  tenant-a-guestbook \
  tenant-b-guestbook \
  --ignore-not-found
kubectl apply -f "$SCRIPT_DIR/argocd/kind-apps.yaml"

printf '\nDemo installed.\n'
printf 'Kubeconfig: %s\n' "$KUBECONFIG"
printf 'Inspect apps: kubectl --kubeconfig "%s" get applications -n argocd\n' "$KUBECONFIG"
