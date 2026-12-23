#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
CLUSTER_NAME="multi-tenant-demo"
KUBECONFIG="$SCRIPT_DIR/.kind-kubeconfig"

if ! command -v kind >/dev/null 2>&1; then
  printf 'Required command not found: kind\n' >&2
  exit 1
fi

kind delete cluster --name "$CLUSTER_NAME"
rm -f "$KUBECONFIG"

printf 'Demo cluster and kubeconfig removed.\n'
