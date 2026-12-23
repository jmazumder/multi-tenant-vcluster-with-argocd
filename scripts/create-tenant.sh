#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
source "$SCRIPT_DIR/scripts/lib/tenant.sh"
KUBECONFIG="$SCRIPT_DIR/.kind-kubeconfig"
export KUBECONFIG

if [[ $# -ne 1 ]]; then
  printf 'Usage: %s <tenant-name>\n' "$0" >&2
  exit 2
fi

tenant="$1"
if [[ ! "$tenant" =~ ^[a-z0-9]([-a-z0-9]*[a-z0-9])?$ ]] || (( ${#tenant} > 51 )); then
  printf 'Tenant name must be a DNS label of at most 51 characters.\n' >&2
  exit 2
fi

for command in kubectl vcluster jq; do
  if ! command -v "$command" >/dev/null 2>&1; then
    printf 'Required command not found: %s\n' "$command" >&2
    exit 1
  fi
done

if [[ ! -f "$KUBECONFIG" ]]; then
  printf 'Kind kubeconfig not found: %s. Run ./scripts/bootstrap.sh first.\n' "$KUBECONFIG" >&2
  exit 1
fi

kubectl get namespace argocd >/dev/null
if kubectl -n argocd get secret "${tenant}-cluster" >/dev/null 2>&1; then
  printf 'Tenant cluster "%s" is already registered with Argo CD.\n' "$tenant" >&2
  exit 1
fi

vcluster create "$tenant" \
  --namespace "$tenant" \
  --driver helm \
  --connect=false

tenant_kubeconfig="$(mktemp)"
trap 'rm -f "$tenant_kubeconfig"' EXIT

apply_tenant_project "$tenant"
register_tenant_cluster "$tenant" "$tenant_kubeconfig"

printf '\nTenant "%s" created and registered.\n' "$tenant"
printf 'Argo CD will discover it and deploy hello-world and nginx automatically.\n'
