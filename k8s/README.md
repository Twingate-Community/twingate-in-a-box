# Twingate in a Cluster

A Helm chart that puts a Twingate Connector and Gateway into a cluster you already have,
with demo apps to show what they do. It installs the
[Twingate Kubernetes Operator](https://github.com/Twingate/kubernetes-operator) as a
subchart, and the operator registers the Connector, the Gateway and the apps in your
Twingate tenant. Helm does the whole install, with no Terraform or wrapper script.

It is the Kubernetes counterpart of [Twingate in a Box](../README.md), which runs the same
stack as Docker containers on a single VM.

What you get:

| Resource | Address | What it shows |
| --- | --- | --- |
| Echo | `https://echo.cluster.internal/headers` | The identity headers and signed token the Gateway injects. Always on. |
| Grafana | `https://grafana.cluster.internal` | Sign-in from the Gateway's signed token, with Twingate groups mapped to Grafana roles. Comes with Prometheus and dashboards for the Gateway and Connector. |
| The cluster | `k8s.cluster.internal` | `kubectl` as yourself. The Gateway impersonates you by your Twingate email and groups, and plain Kubernetes RBAC decides what you can do. |

> **Warning:** Use a spare cluster, such as kind, k3d, minikube or a throwaway cloud
> cluster.
>
> - Every user in your tenant can reach the cluster through `k8s.cluster.internal`, with
>   read-only access to the `twingate-in-a-cluster` namespace, Secrets excluded.
> - Members of the admin group get `cluster-admin` over the **whole cluster**.
> - With `tls: true` you trust the Gateway's CA on your machine. Its private key is thrown
>   away once the certificate is issued, so it cannot sign anything else, but remove it
>   when you are done anyway.

## Requirements

- A Kubernetes cluster and a kubeconfig context with cluster-admin. The chart creates
  CRDs and ClusterRoleBindings.
- Outbound internet access from the cluster. No inbound ports, LoadBalancers or Ingress
  are needed. Clients arrive through the Connector, which dials out.
- No Twingate operator already running in the cluster, and no Twingate CRDs left behind by
  an older one. The install checks for both. See
  [Clusters that already run the Twingate operator](#clusters-that-already-run-the-twingate-operator).
- Helm 3.8 or later, for OCI chart dependencies, and `kubectl`.
- The Twingate Client on the machine you test from.

For a local cluster, either of these is enough:

```bash
kind create cluster --name twingate-in-a-cluster
# or
k3d cluster create twingate-in-a-cluster
```

## Before you install

Do these in the Admin Console of your Twingate tenant.

1. **Create an API token.** Go to **Settings > API** and create a token with
   **Read, Write and Provision** permissions.
2. **Create a Remote Network** called `Twingate in a Cluster`. The operator finds it by name
   but cannot create one. To use a different name, set
   `operator.twingateOperator.remoteNetworkName`.

You also need your network name: the `<network>` in `<network>.twingate.com`.

## Install

The chart isn't published yet, so install it from this repo. Fetch the operator subchart
first:

```bash
helm dependency build k8s
```

Then install it into the `twingate-in-a-cluster` namespace. The chart refuses any other
namespace.

```bash
export TG_API_TOKEN=<token>
export TG_NETWORK=<network>

helm install twingate-in-a-cluster ./k8s \
  -n twingate-in-a-cluster --create-namespace \
  --set operator.twingateOperator.apiKey="$TG_API_TOKEN" \
  --set operator.twingateOperator.network="$TG_NETWORK" \
  --set operator.gateway.twingate.network="$TG_NETWORK"
```

The network goes in twice because Helm cannot pass a parent value down into a subchart.
The chart fails before creating anything if the two don't match, the token is missing, or
another operator is already running.

When the install finishes, Helm prints the next steps. These are the same steps as
[Check that it works](#check-that-it-works) below, filled in with your values.

## Check that it works

### 1. The operator registers everything

```bash
kubectl -n twingate-in-a-cluster get pods
kubectl -n twingate-in-a-cluster get twingate
```

Each object gets an ID once the operator has created it in Twingate. Expect the following:

- **Pods:** the operator, the Gateway, the Connector, echo, and, with Grafana on, Grafana
  and Prometheus. All of them `Running`.
- **One Connector**, `twingate-in-a-cluster-connector`. In the Admin Console it is called
  `tiac-connector` and should show as connected in the `Twingate in a Cluster` Remote
  Network.
- **One Gateway**, `twingate-in-a-cluster-gateway`, and its CA,
  `twingate-in-a-cluster-gateway-ca`.
- **Resources:** the cluster, echo, and Grafana.
- **Access grants:** `Everyone` on all three Resources, plus the admin group on the cluster
  and Grafana.
- **One group**, `Twingate in a Cluster Admins`, which starts empty.

### 2. Trust the Gateway's CA

Skip this step if you installed with `tls=false`.

```bash
kubectl -n twingate-in-a-cluster get secret twingate-in-a-cluster-gateway-tls \
  -o jsonpath='{.data.ca\.crt}' | base64 -d > twingate-in-a-cluster-ca.pem
```

| OS | Command |
| --- | --- |
| macOS | `sudo security add-trusted-cert -d -r trustRoot -k /Library/Keychains/System.keychain twingate-in-a-cluster-ca.pem` |
| Linux | `sudo cp twingate-in-a-cluster-ca.pem /usr/local/share/ca-certificates/twingate-in-a-cluster-ca.crt && sudo update-ca-certificates` |
| Windows | `certutil -addstore -f Root twingate-in-a-cluster-ca.pem` (elevated prompt) |

Restart your browser afterwards so it picks the CA up.

### 3. Web apps

Sign in to the Twingate Client. The three Resources should show up.

- **Echo:** open `https://echo.cluster.internal/headers`. You should see `X-Twingate-User` set
  to your email, `X-Twingate-Groups` listing your groups, and an `Authorization` header
  with the signed token.
- **Grafana:** open `https://grafana.cluster.internal`. You should be signed in with no
  password, as a **Viewer**.

### 4. Kubernetes as yourself

1. In the Client, hover **Twingate in a Cluster Kubernetes** and click
   **Sync Kubernetes Configuration**. This adds a context to `~/.kube/config`.
2. Run commands against that context:

   ```bash
   kubectl --context <that context> auth whoami                       # your Twingate email and groups
   kubectl --context <that context> -n twingate-in-a-cluster get twingate  # allowed: Everyone can view here
   kubectl --context <that context> -n kube-system get pods            # denied: and nowhere else
   ```

### 5. Watch access change

1. In the Admin Console, add yourself to **Twingate in a Cluster Admins**.
2. Reconnect the Client.
3. Run the `kube-system` command again. It now succeeds, because the admin group has
   `cluster-admin`. `kubectl --context <that context> auth whoami` lists the admin group
   too.
4. Reload Grafana. You are now an **Admin**.

Remove yourself from the group, reconnect, and both go back to the minimal access.

## Settings

Pass any of these with `--set` or a values file. Run `helm upgrade` with the same flags to
change them on a running install.

| Value | Default | What it does |
| --- | --- | --- |
| `operator.twingateOperator.apiKey` | none, required | Twingate API token with Read, Write and Provision permissions. |
| `operator.twingateOperator.network` | none, required | Your Twingate network name. |
| `operator.gateway.twingate.network` | none, required | Must match `operator.twingateOperator.network`. |
| `operator.twingateOperator.remoteNetworkName` | `Twingate in a Cluster` | The existing Remote Network the Connector joins. |
| `operator.twingateOperator.host` | `twingate.com` | Only for networks outside `twingate.com`. Also set `operator.gateway.twingate.host`. |
| `apps.grafana` | `true` | Grafana, Prometheus and the dashboards. |
| `tls` | `true` | Serve the web apps over https with the Gateway's CA. `false` serves plain http. Traffic is still encrypted inside the Twingate tunnel, and there is no CA to trust. |
| `adminGroup` | `Twingate in a Cluster Admins` | Twingate group that gets `cluster-admin` and the Grafana Admin role. The operator creates it empty. |

Every app uses the one `*.cluster.internal` wildcard certificate, so turning apps on or off
never reissues it or changes the CA you trusted.

## Uninstall

```bash
helm uninstall twingate-in-a-cluster -n twingate-in-a-cluster
```

Before Helm removes anything, a pre-delete hook deletes the chart's Twingate objects in order
while the operator is still running: grants, Resources, the Gateway, its CA, the Connector,
then the group. Check that it worked:

- **The Admin Console:** the Connector, the Resources and the `Twingate in a Cluster Admins`
  group are gone. The Remote Network is yours and stays. Delete it by hand if you are done
  with it.
- **The cluster:** this should list nothing.

  ```bash
  kubectl -n twingate-in-a-cluster get twingate
  ```

Two things are left behind on purpose:

- **The CRDs.** Helm never deletes CRDs. Remove them with
  `kubectl get crd -o name | grep twingate.com | xargs kubectl delete` once nothing else
  uses them.
- **The namespace.** Remove it with `kubectl delete namespace twingate-in-a-cluster`.

Untrust the CA as well:

| OS | Command |
| --- | --- |
| macOS | `sudo security delete-certificate -c "<CA common name>" /Library/Keychains/System.keychain` |
| Linux | `sudo rm /usr/local/share/ca-certificates/twingate-in-a-cluster-ca.crt && sudo update-ca-certificates --fresh` |
| Windows | `certutil -delstore Root "<CA common name>"` (elevated prompt) |

Get the CA's common name with `openssl x509 -in twingate-in-a-cluster-ca.pem -noout -subject`.

If you were testing on a throwaway kind or k3d cluster, deleting the cluster takes care of
the CRDs and the namespace. Run `helm uninstall` first anyway, or the objects in your
Twingate tenant are left behind.

## Troubleshooting

**An object has no ID.** The operator hasn't created it in Twingate. Check its logs:

```bash
kubectl -n twingate-in-a-cluster logs deploy/twingate-in-a-cluster-operator
```

The usual causes are a token without Provision permission, or no Remote Network with the
name in `remoteNetworkName`.

**A Resource doesn't appear in the Client.** Either it has no access grant yet, or the
Client hasn't refreshed. Check `kubectl -n twingate-in-a-cluster get twingateresourceaccesses`,
then reconnect the Client.

**The browser rejects the certificate.** The CA isn't trusted, or the browser was open
when you trusted it. Firefox keeps its own trust store, so either import the CA there or
set `security.enterprise_roots.enabled` to `true`.

**`helm uninstall` hangs or fails.** Look at the teardown Job. Each step is an init
container named after what it deletes:

```bash
kubectl -n twingate-in-a-cluster get pods -l job-name=twingate-in-a-cluster-teardown
kubectl -n twingate-in-a-cluster logs job/twingate-in-a-cluster-teardown --all-containers
```

If the operator is already gone, custom resources stay in `Terminating` because nothing
clears their finalizers. Delete their Twingate counterparts in the Admin Console, then
remove the finalizers:

```bash
for kind in twingateresourceaccesses twingateresources twingategateways twingatecertificateauthorities twingateconnectors twingategroups; do
  kubectl -n twingate-in-a-cluster get "$kind" -o name \
    | xargs -r -I{} kubectl -n twingate-in-a-cluster patch {} --type=merge -p '{"metadata":{"finalizers":null}}'
done
```

## Clusters that already run the Twingate operator

The install stops if any other Twingate operator Deployment exists in the cluster. By
default an operator watches every namespace, so two operators would both reconcile the
chart's resources and fight over their finalizers. The result would be two Connectors and
duplicate Resources. CRDs are cluster-wide as well, so even a namespace-scoped operator
would have to run the same CRD version as this chart.

The install also stops if Twingate CRDs from an older operator are still there with no
operator running. Helm never replaces existing CRDs, and with old ones the API server
silently drops newer fields. Web Apps, for example, would be served as plain http. The
error message gives the command to delete them.

Use a separate cluster. A local kind or k3d cluster is enough.

## How it works

- **[`Chart.yaml`](Chart.yaml)** depends on `twingate-operator` under the alias
  `operator`. That chart bundles the Gateway chart, configured under `operator.gateway`.
  It creates the Gateway, its CA and TLS certificate, and the cluster Resource.
- **[`templates/connector.yaml`](templates/connector.yaml)** declares the Connector,
  with metrics turned on for Prometheus.
- **[`templates/apps/`](templates/apps)** holds the demo apps. Each one is published as a
  Web App by annotations on its Service, and the operator turns those into a Twingate
  Resource.
- **[`templates/groups.yaml`](templates/groups.yaml)**,
  **[`access.yaml`](templates/access.yaml)** and
  **[`rbac.yaml`](templates/rbac.yaml)** define the admin group, who can reach each
  Resource, and what each group can do in Kubernetes. The admin group is granted the
  cluster and Grafana directly, because the Gateway only passes on groups that grant
  access to the Resource.
- **[`templates/preflight.yaml`](templates/preflight.yaml)** checks the namespace, the
  required values and for an existing operator before anything is created.
- **[`templates/hooks/`](templates/hooks)** holds a pre-delete Job that deletes the
  Twingate objects in dependency order at uninstall, while the operator is still running
  to clear their finalizers.

The operator's CRDs come from the operator subchart, which Helm installs on first install
only. Twingate in a Cluster is meant to be installed, tried out and uninstalled. To keep a
setup running longer, upgrade the operator by following the
[operator's own upgrade procedure](https://github.com/Twingate/kubernetes-operator),
which covers updating its CRDs.

To render the chart without a cluster, for example to review a change, `helm template`
also needs a CA name. On a real install the Gateway chart derives one from the cluster:

```bash
helm template twingate-in-a-cluster ./k8s -n twingate-in-a-cluster \
  --set operator.twingateOperator.apiKey=x \
  --set operator.twingateOperator.network=example \
  --set operator.gateway.twingate.network=example \
  --set operator.gateway.twingateOperator.gateway.certificateAuthority.name=render-test
```
