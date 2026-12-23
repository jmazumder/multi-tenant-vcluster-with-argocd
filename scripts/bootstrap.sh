#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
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

kind create cluster \
  --name "$CLUSTER_NAME" \
  --config "$SCRIPT_DIR/kind-config.yaml" \
  --kubeconfig "$KUBECONFIG" \
  --wait 120s

kubectl create namespace argocd
kubectl apply -n argocd -f "$ARGOCD_MANIFEST"
kubectl wait --namespace argocd \
  --for=condition=Available deployment \
  --all \
  --timeout=300s

for tenant in tenant-a tenant-b; do
  vcluster create "$tenant" \
    --namespace "$tenant" \
    --driver helm \
    --connect=false
done

register_tenant_cluster() {
  local tenant="$1"
  local tenant_kubeconfig="$2"
  local server="https://${tenant}.${tenant}.svc.cluster.local:443"
  local context cluster user token ca_data

  vcluster connect "$tenant" \
    --namespace "$tenant" \
    --service-account default/argocd-manager \
    --cluster-role cluster-admin \
    --server "$server" \
    --background-proxy=false \
    --print > "$tenant_kubeconfig"

  context="$(kubectl --kubeconfig "$tenant_kubeconfig" config current-context)"
  cluster="$(kubectl --kubeconfig "$tenant_kubeconfig" config view -o json |
    jq -er --arg context "$context" '.contexts[] | select(.name == $context) | .context.cluster')"
  user="$(kubectl --kubeconfig "$tenant_kubeconfig" config view -o json |
    jq -er --arg context "$context" '.contexts[] | select(.name == $context) | .context.user')"
  token="$(kubectl --kubeconfig "$tenant_kubeconfig" config view --raw -o json |
    jq -er --arg user "$user" '.users[] | select(.name == $user) | .user.token')"
  ca_data="$(kubectl --kubeconfig "$tenant_kubeconfig" config view --raw -o json |
    jq -er --arg cluster "$cluster" '.clusters[] | select(.name == $cluster) | .cluster["certificate-authority-data"]')"

  jq -n \
    --arg name "$tenant" \
    --arg server "$server" \
    --arg token "$token" \
    --arg ca_data "$ca_data" \
    '{
      apiVersion: "v1",
      kind: "Secret",
      metadata: {
        name: ($name + "-cluster"),
        namespace: "argocd",
        labels: {"argocd.argoproj.io/secret-type": "cluster"}
      },
      stringData: {
        name: $name,
        server: $server,
        config: ({
          bearerToken: $token,
          tlsClientConfig: {insecure: false, caData: $ca_data}
        } | tojson)
      }
    }' | kubectl apply -f -
}

register_tenant_cluster tenant-a "$tenant_a_kubeconfig"
register_tenant_cluster tenant-b "$tenant_b_kubeconfig"
kubectl apply -f "$SCRIPT_DIR/argocd/tenants.yaml"
kubectl apply -f "$SCRIPT_DIR/argocd/kind-apps.yaml"

printf '\nDemo installed.\n'
printf 'Kubeconfig: %s\n' "$KUBECONFIG"
printf 'Inspect apps: kubectl --kubeconfig "%s" get applications -n argocd\n' "$KUBECONFIG"
