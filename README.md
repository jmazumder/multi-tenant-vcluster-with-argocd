# Kind + vCluster + Argo CD multi-tenancy demo

This local demo runs one Kind host cluster, a central Argo CD installation, and
two vClusters. Argo CD deploys both sample apps into every registered tenant
vCluster using per-tenant `AppProject` policies. Each project is restricted to
its tenant cluster and the namespaces managed by the demo.

## Prerequisites

- Docker
- `kind`
- `kubectl`
- `vcluster` CLI
- `jq`

On macOS with Homebrew, install the command-line tools with:

```sh
brew install kind kubectl jq
brew install loft-sh/tap/vcluster
```

Install Docker Desktop separately and make sure its daemon is running.

The demo needs internet access to download the Argo CD install manifest, pull
the vCluster images, and clone the public sample application repository.

## Start the demo

From this directory, run:

```sh
./scripts/bootstrap.sh
```

The bootstrap script reuses the Kind cluster and tenant vClusters if they
already exist, so it can continue after an interrupted setup.

The script creates a `multi-tenant-demo` Kind cluster and stores its admin
kubeconfig in `.kind-kubeconfig` (ignored by Git). It installs Argo CD, creates
the `tenant-a` and `tenant-b` vClusters, registers them with Argo CD using the
`tenant: "true"` cluster label, creates their scoped AppProjects, then applies
the `tenant-sample-apps` parent Application. The two ApplicationSets from the
public [`argo-cd-apps`](https://github.com/jmazumder/argo-cd-apps) repository
deploy Hello World and NGINX into every registered tenant cluster.
The Kind config maps optional ingress ports to host ports `8081` and `8444`,
which work with rootless Podman; no ingress controller is installed by default.

Create future tenants using the helper so they are registered and bootstrapped
automatically:

```sh
./scripts/create-tenant.sh tenant-c
```

The helper creates the vCluster, creates its restricted AppProject, and
registers it with the tenant label. The ApplicationSets then create both apps
in the new tenant's `hello-world` and `nginx` namespaces. Use this helper for
new tenants; a vCluster created outside it will not be registered with Argo CD.

Check the generated Applications and workloads:

```sh
kubectl --kubeconfig .kind-kubeconfig get applications,applicationsets -n argocd
vcluster connect tenant-a -n tenant-a -- kubectl get deployments,services -A
vcluster connect tenant-b -n tenant-b -- kubectl get deployments,services -A
```

The applications may take a few minutes to become healthy while images are
pulled.

To try the tenant-a HTTP service:

```sh
vcluster connect tenant-a -n tenant-a -- \
  kubectl port-forward -n hello-world svc/hello-world 8080:80
curl http://localhost:8080
```

To open the Argo CD UI, port-forward the server:

```sh
kubectl --kubeconfig .kind-kubeconfig -n argocd \
  port-forward svc/argocd-server 8080:443
```

Visit <https://localhost:8080>. The initial `admin` password is available with:

```sh
kubectl --kubeconfig .kind-kubeconfig -n argocd \
  get secret argocd-initial-admin-secret \
  -o jsonpath='{.data.password}' | base64 -D
```

## Tear down

When you are finished testing, delete the named local Kind cluster and all of
its vClusters and apps, and remove its generated kubeconfig:

```sh
./scripts/destroy.sh
```

## What this demonstrates (and what it does not)

- Tenant A and tenant B have separate virtual Kubernetes API servers and
  namespaces.
- Argo CD cluster credentials are scoped to each vCluster. The Argo CD projects
  also restrict each app to its own cluster and namespace and disallow
  cluster-scoped resources.
- The Argo CD admin still manages both tenants. This is a local demonstration,
  not a production security boundary: configure Argo CD RBAC/SSO and review
  vCluster resource isolation, networking, and credential policies before
  adapting the pattern for real tenants.
