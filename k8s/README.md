# Twingate in a Cluster

A Helm chart that adds a Twingate Connector, a Gateway and a few demo apps to a Kubernetes
cluster, so you can try Twingate's Kubernetes and Web App access in a few minutes. It is
the Kubernetes counterpart of [Twingate in a Box](../README.md).

| Resource | Address | What it shows |
| --- | --- | --- |
| The cluster | `k8s.cluster.internal` | Automatically authenticates `kubectl` commands with your Twingate identity. Groups are mapped to roles within the cluster. |
| Grafana | `https://grafana.cluster.internal` | Sign-in with no password, with your Twingate groups mapped to Grafana roles. |
| Echo | `https://echo.cluster.internal/headers` | Shows identity headers and the signed token the Gateway adds to each request. |

> **Warning:** Use a new or spare cluster. Every user in your
> tenant gets read-only access to the `twingate-in-a-cluster` namespace, and members of
> the admin group get `cluster-admin` on the whole cluster. To avoid issues, clusters with the Twingate
> Operator already installed will fail installation.

## Requirements

- A new or spare Kubernetes cluster, local or in the cloud, without the Twingate operator
  installed. You need `kubectl` access to it as cluster-admin. The cluster needs outbound
  internet access but no inbound ports.
- Helm 3.8 or later.
- The Twingate Client on the machine you test from.

`kind` or `k3d` are good options to test locally. To start a cluster, run one of the following once you have the tool installed:

```bash
kind create cluster --name twingate-in-a-cluster
k3d cluster create twingate-in-a-cluster
```

## Before you install

In the Twingate Admin Console:

1. Go to **Settings > API** and create a token with **Read, Write and Provision**
   permissions.
2. Create a Remote Network called `Twingate in a Cluster`.

You also need your network name: the `<network>` in your admin console url. Example: `https://<network>.us1.twingate.com`.

## Install

```bash
export TG_API_TOKEN=<token>
export TG_NETWORK=<network>

helm install twingate-in-a-cluster oci://ghcr.io/twingate-community/charts/twingate-in-a-cluster \
  -n twingate-in-a-cluster --create-namespace \
  --set operator.twingateOperator.apiKey="$TG_API_TOKEN" \
  --set operator.twingateOperator.network="$TG_NETWORK" \
  --set operator.gateway.twingate.network="$TG_NETWORK"
```

The network name goes in twice, and both values must match. When the install finishes,
Helm prints the steps below with your values filled in.

This installs the latest release. To pin one, add `--version <version>`.

To install from a clone instead, run `helm dependency build k8s` and use `./k8s` in
place of the `oci://` address.

To skip trusting a CA in step 2, add `--set tls=false`. The web apps are then served over
`http://`, still encrypted inside the Twingate tunnel. `kubectl` access works the same
either way.

## Try it out

Steps 1 and 2 use your admin context, the one you installed with. From step 3 on, `kubectl`
goes through Twingate as you.

### 1. Check that everything is up

```bash
kubectl -n twingate-in-a-cluster get pods
kubectl -n twingate-in-a-cluster get twingate
```

All pods should be `Running` and every Twingate object should have an ID. In the Admin
Console, the Connector `tiac-connector` should show as "Connected".

### 2. Trust the Gateway's CA

Skip this if you installed with `--set tls=false`.

```bash
kubectl -n twingate-in-a-cluster get secret twingate-in-a-cluster-gateway-tls \
  -o jsonpath='{.data.ca\.crt}' | base64 -d > twingate-in-a-cluster-ca.pem
```

| OS | Command |
| --- | --- |
| macOS | `sudo security add-trusted-cert -d -r trustRoot -k /Library/Keychains/System.keychain twingate-in-a-cluster-ca.pem` |
| Linux | `sudo cp twingate-in-a-cluster-ca.pem /usr/local/share/ca-certificates/twingate-in-a-cluster-ca.crt && sudo update-ca-certificates` |
| Windows | `certutil -addstore -f Root twingate-in-a-cluster-ca.pem` (elevated prompt) |

Then restart your browser.

### 3. Switch kubectl to Twingate

Sign in to the Twingate Client. Hover **Twingate in a Cluster** and click
**Sync Kubernetes Configuration**, which adds a context to `~/.kube/config`. Then switch to
it:

```bash
kubectl config use-context twingate-twingate-in-a-cluster

kubectl auth whoami                                # your Twingate email and groups
kubectl -n twingate-in-a-cluster get twingate      # allowed
kubectl -n kube-system get pods                    # denied
kubectl -n twingate-in-a-cluster exec deploy/grafana -- id   # denied
```

### 4. Open the web apps

With `tls=false`, use `http://` in these addresses.

- **Echo** at `https://echo.cluster.internal/headers` shows your email, your groups and
  the signed token.
- **Grafana** at `https://grafana.cluster.internal` signs you in as a **Viewer**.

### 5. Change your access

1. In the Admin Console, add yourself to **Twingate in a Cluster Admins**.
2. Reconnect the Client.
3. Run the `kube-system` and `exec` commands again. They now succeed.
4. Reload Grafana. You are now an **Admin**.

Remove yourself from the group and reconnect to go back to the read-only roles. Stay in it
for step 6.

### 6. Record a shell session

The Gateway records every `kubectl exec` that goes through Twingate, keystrokes and output,
along with who ran it. As a member of the admin group, open a shell in the Grafana pod:

```bash
kubectl -n twingate-in-a-cluster exec -it deploy/grafana -- bash
```

Then run a few commands so the recording has something in it, and exit:

```bash
whoami
hostname
cat /etc/os-release
ls -la /etc/grafana
env | grep GF_AUTH
exit
```

Commands run without a shell are recorded too:

```bash
kubectl -n twingate-in-a-cluster exec deploy/grafana -- ps aux
```

### 7. Play a session back

The Gateway writes each recording to its log as an
[asciicast](https://docs.asciinema.org/manual/asciicast/v2/). Both commands below need
[jq](https://jqlang.org/). List the recorded sessions, with start time, user and command:

```bash
kubectl -n twingate-in-a-cluster logs deploy/twingate-in-a-cluster-gateway | jq -rR 'fromjson? | select(.logger=="session_recording" and .asciicast_sequence_num==1) | .asciicast | split("\n")[0] | fromjson | [(.timestamp|todate), .user, .command] | @tsv' | cat -n
```

Set `N` to a number from the list, or `0` for the latest, and save that session to
`session_<N>.cast`:

```bash
N=0
kubectl -n twingate-in-a-cluster logs deploy/twingate-in-a-cluster-gateway | jq -nrR --argjson n "$N" 'reduce (inputs|fromjson?|select(.logger=="session_recording")) as $r ([]; if $r.asciicast_sequence_num==1 then .+[[$r]] else .[-1]+=[$r] end) | .[$n-1] | map(.asciicast|split("\n")) | .[0][0], (.[][1:][]|select(.!=""))' > "session_${N}.cast"
```

Open the session player in the Admin Console at
`https://<network>.twingate.com/sessionplayer` and load the file. To print the session
to the terminal instead, for copying and pasting, leave off `> "session_${N}.cast"`.

Recordings live only in the Gateway's log, so they are gone when the Gateway pod is
replaced, such as by `helm upgrade`. If two sessions run at the same time, their recordings
can get mixed together.

Steps 6 and 7 need Grafana, so they are skipped with `--set apps.grafana=false`.

## Settings

Pass these with `--set`. To change them later, run `helm upgrade` with the same flags.

| Value | Default | What it does |
| --- | --- | --- |
| `operator.twingateOperator.apiKey` | required | Your Twingate API token. |
| `operator.twingateOperator.network` | required | Your Twingate network name. |
| `operator.gateway.twingate.network` | required | The same network name again. |
| `operator.twingateOperator.remoteNetworkName` | `Twingate in a Cluster` | The Remote Network the Connector joins. |
| `apps.grafana` | `true` | Install Grafana and Prometheus. |
| `tls` | `true` | Serve the web apps over https. Set to `false` for http and no CA to trust. |
| `adminGroup` | `Twingate in a Cluster Admins` | The group that gets `cluster-admin` and the Grafana Admin role. |

## Uninstall

Switch back to the admin context you installed with. Uninstalling removes the Gateway, so
it can't run through Twingate.

```bash
kubectl config use-context <your admin context>
helm uninstall twingate-in-a-cluster -n twingate-in-a-cluster
```

This removes everything the chart created in your Twingate tenant. The Remote Network is
yours to delete by hand. On a throwaway cluster, delete the cluster next and you are done.
Run `helm uninstall` first, though, or the objects in your tenant are left behind.

On a cluster you keep, also remove the namespace and the Twingate CRDs:

```bash
kubectl delete namespace twingate-in-a-cluster
kubectl get crd -o name | grep twingate.com | xargs kubectl delete
```

Finally, untrust the CA. Get its common name with
`openssl x509 -in twingate-in-a-cluster-ca.pem -noout -subject`, then:

| OS | Command |
| --- | --- |
| macOS | `sudo security delete-certificate -c "<common name>" /Library/Keychains/System.keychain` |
| Linux | `sudo rm /usr/local/share/ca-certificates/twingate-in-a-cluster-ca.crt && sudo update-ca-certificates --fresh` |
| Windows | `certutil -delstore Root "<common name>"` (elevated prompt) |

## Troubleshooting

**The install fails before creating anything.** The error says what to fix: a missing
value, mismatched network names, the wrong namespace, an existing Twingate operator, or
Twingate CRDs left over from an older one.

**An object has no ID.** Check the operator's logs. The usual cause is a token without
Provision permission, or no Remote Network with the expected name.

```bash
kubectl -n twingate-in-a-cluster logs deploy/twingate-in-a-cluster-operator
```

**A Resource doesn't appear in the Client.** Reconnect the Client.

**The browser rejects the certificate.** Trust the CA, then restart the browser. Firefox
uses its own trust store: import the CA there, or set `security.enterprise_roots.enabled`
to `true`. Clearing cache and cookies for the URL may also be necessary if accessed with a different CA in previous runs.

**`helm uninstall` hangs.** Check the teardown Job's logs:

```bash
kubectl -n twingate-in-a-cluster logs job/twingate-in-a-cluster-teardown --all-containers
```

If objects are stuck in `Terminating` after the operator is gone, delete them in the Admin
Console, then clear their finalizers:

```bash
for kind in twingateresourceaccesses twingateresources twingategateways twingatecertificateauthorities twingateconnectors twingategroups; do
  kubectl -n twingate-in-a-cluster get "$kind" -o name \
    | xargs -r -I{} kubectl -n twingate-in-a-cluster patch {} --type=merge -p '{"metadata":{"finalizers":null}}'
done
```

## How it works

The chart installs the
[Twingate Kubernetes Operator](https://github.com/Twingate/kubernetes-operator) and its
bundled Gateway chart, then describes the Connector, the apps and their access as
Kubernetes objects. The operator creates the matching objects in your Twingate tenant.

This chart is for trying Twingate out. To run the operator long term, install it directly
and follow its upgrade guide.
