register_tenant_cluster() {
  local tenant="$1"
  local tenant_kubeconfig="$2"
  # The vCluster API certificate covers this short service hostname, not its full DNS name.
  local server="https://${tenant}.${tenant}:443"
  local context cluster user token ca_data

  vcluster --silent connect "$tenant" \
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

  for namespace in hello-world nginx; do
    vcluster --silent connect "$tenant" \
      --namespace "$tenant" \
      --background-proxy=false \
      -- kubectl apply -f - <<EOF
apiVersion: v1
kind: Namespace
metadata:
  name: ${namespace}
EOF
  done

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
        labels: {
          "argocd.argoproj.io/secret-type": "cluster",
          tenant: "true"
        }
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

apply_tenant_project() {
  local tenant="$1"

  kubectl apply -f - <<EOF
apiVersion: argoproj.io/v1alpha1
kind: AppProject
metadata:
  name: ${tenant}
  namespace: argocd
spec:
  description: Argo CD permissions scoped to the ${tenant} tenant cluster.
  sourceRepos:
    - https://github.com/jmazumder/argo-cd-apps.git
  destinations:
    - name: ${tenant}
      namespace: hello-world
    - name: ${tenant}
      namespace: nginx
  clusterResourceWhitelist: []
  namespaceResourceWhitelist:
    - group: apps
      kind: Deployment
    - group: ""
      kind: Service
    - group: ""
      kind: ConfigMap
EOF
}
