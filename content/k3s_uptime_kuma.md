---
title: Uptime Kuma on k3s
date: "2027-01-01"
tags:
  - kubernetes
  - k3s
  - monitoring
  - firewall
---

> [!INFO] Repository
> Coming Soon!

The goal was simple: run a small, useful service on a single-node k3s cluster using a low-memory dev box (3.6 GB of RAM), and exercise the core Kubernetes building blocks along the way. [Uptime Kuma](https://github.com/louislam/uptime-kuma) fit the bill. It is a lightweight status monitor that needs roughly 150 MB of memory, and it complements the Prometheus and Grafana stack from the [[monitoring_role|monitoring role]].

What was supposed to be a quick deployment turned into a firewall debugging session, which ended up being the most valuable part of the exercise.

![Uptime Kuma Dashboard](uptime-kuma.png)

## The cluster was broken before anything was deployed

Right after installing k3s, every pod in `kube-system` was crash looping. CoreDNS had restarted almost 700 times in two days, and `local-path-provisioner`, `metrics-server`, and the Traefik installers were all failing.

The logs told the story. CoreDNS could not reach its upstream resolver, and the provisioner could not reach the Kubernetes API through its service address:

```
[ERROR] plugin/errors: ... read udp 10.42.0.3:46591->8.8.8.8:53: i/o timeout
level=fatal msg="Error starting daemon: ... dial tcp 10.43.0.1:443: i/o timeout"
```

When everything in `kube-system` fails at once with timeouts, the usual suspect is that pods cannot talk to anything. The node itself could reach the API server at `10.43.0.1`, but pods could not.

### Finding the culprit

The host runs [FireHOL](https://firehol.org/), and it had loaded its rules into the **legacy** iptables tables, while k3s manages its own rules through **iptables-nft**. Both sets of rules are evaluated, so a drop in either one kills the packet.

```
*filter
:INPUT DROP [0:0]
:FORWARD DROP [0:0]
:OUTPUT DROP [0:0]
...
-A INPUT -m limit --limit 1/sec -j NFLOG --nflog-prefix "DROP UNMATCHED IN-unknown:"
-A INPUT -j DROP
```

FireHOL only permits traffic on interfaces it has been told about. Pod traffic arrives on the `cni0` bridge, which FireHOL knew nothing about, so it fell straight through to `DROP UNMATCHED`. Traffic from the host itself arrives on loopback, which is why `curl` worked from the node but not from a pod.

Stopping FireHOL was not enough, because stopping the service did not flush the legacy tables. Clearing them confirmed the diagnosis: every pod came up and stayed up within seconds.

### Fixing it properly

Turning the firewall off is not a fix. The first attempt set `policy accept` on `cni0`, which works, but leaves every port on the host open to every pod. The final configuration only allows what the cluster actually needs:

```bash
interface4 cni0 k8s_pods
    policy reject
    server custom k8sapi tcp/6443 default accept    # pods -> API server
    server custom kubelet tcp/10250 default accept  # metrics-server -> kubelet
    client all accept

router4 pod2pod inface cni0 outface cni0
    route all accept                                # pod-to-pod, incl. CoreDNS

router4 pods2world inface cni0 outface "${LAN_IF}"
    route dns accept                                # CoreDNS upstream lookups
    route "http https" accept                       # outbound web: updates, RDAP, monitors

router4 lan2pods inface "${LAN_IF}" outface cni0
    route custom traefik "tcp/8000 tcp/8443" default accept   # Traefik ingress
```

FireHOL was reloaded with `firehol try`, which rolls back automatically if the new rules lock you out. Then all `kube-system` pods were deleted to force fresh connections, since existing connections would otherwise be allowed through by connection tracking and prove nothing.

## Deploying Uptime Kuma

The deployment is a single manifest containing a namespace, a persistent volume claim, a deployment, a service, and an ingress. A few choices are worth calling out:

- **`strategy: Recreate`** — Uptime Kuma stores its data in SQLite on a `ReadWriteOnce` volume. A rolling update would briefly run two pods against the same database file, so the old pod is stopped before the new one starts.
- **Resource requests and limits** — On a 3.6 GB box, every pod gets a memory request of 128Mi and a limit of 384Mi, so one misbehaving service cannot starve the node.
- **Readiness and liveness probes** — Readiness checks the web UI over HTTP, so traffic is only sent once the app is actually serving. Liveness uses a TCP check with a longer delay, so a slow startup is not mistaken for a hung process.
- **Persistent storage** — k3s ships with the `local-path` provisioner, so the claim is satisfied automatically by a directory on the node.

```yaml
  strategy:
    type: Recreate
  ...
          resources:
            requests:
              cpu: 100m
              memory: 128Mi
            limits:
              memory: 384Mi
          readinessProbe:
            httpGet:
              path: /
              port: 3001
          livenessProbe:
            tcpSocket:
              port: 3001
            initialDelaySeconds: 60
```

The full manifest is in the repository.

## Port 80 was already taken

The host already runs a web server on port 80. k3s's built-in load balancer does not bind ports the way a normal server does. It installs iptables rules that redirect incoming traffic to Traefik before the existing server ever sees it. Routing by hostname happens inside Traefik, after the redirect, so a separate hostname does not avoid the conflict.

The solution was to move Traefik off port 80 with a `HelmChartConfig`, which k3s applies to its bundled Traefik chart:

```yaml
apiVersion: helm.cattle.io/v1
kind: HelmChartConfig
metadata:
  name: traefik
  namespace: kube-system
spec:
  valuesContent: |-
    ports:
      web:
        exposedPort: 8880
      websecure:
        exposedPort: 8844
```

The first choice was ports 8080 and 8443, which caused the same problem again. Caddy, which serves the site behind Anubis, listens on `127.0.0.1:8080`. A few hours later the site started returning 404s, even to `curl` on the box itself. The response had no `Server: Caddy` header, and its 19-byte body was `404 page not found`, which is Traefik's default. The k3s redirect rules were catching traffic to port 8080 before Caddy ever saw it, even though Caddy was only bound to loopback. Moving Traefik to ports 8880 and 8844, after checking with `ss -ltnp` that nothing else used them, fixed it.

One more catch: because Traefik's service has a LoadBalancer IP, kube-proxy rewrites traffic for Traefik's external port straight to the Traefik pod's container port, which is **8000**. By the time the firewall's forward rules see the packet, it is headed to port 8000, not the external port. FireHOL's drop counters (`PASS-unknown` climbing on every request) gave that away, and the `lan2pods` rule above reflects the real ports.

## Name resolution

The first hostname used [nip.io](https://nip.io/), which resolves names like `kuma.192.168.1.33.nip.io` to the embedded IP. It failed in the browser because of DNS rebinding protection, which blocks public DNS answers that point to private addresses. Switching the ingress to a local name served by the LAN's own DNS fixed it.

## Pods could resolve names but not reach the web

With the dashboard up, the Uptime Kuma logs still showed two failures:

```
[RDAP] INFO: Uable to update RDAP DNS data from source: fetch failed
[UPDATE-CHECKER] INFO: Failed to check for new versions
```

A throwaway pod confirmed that DNS worked but HTTPS did not:

```bash
kubectl run nettest --rm -it --restart=Never --image=curlimages/curl -- \
  curl -4v --max-time 10 https://data.iana.org
```

FireHOL's drop counters showed `PASS-unknown` climbing, but counters do not say *which* packets are dropped. To find out, a temporary `LOG` rule was inserted directly in front of FireHOL's catch-all drop in the `FORWARD` chain, so only packets that were about to be dropped were logged:

```
FWDDROP IN=cni0 OUT=br0 SRC=10.42.0.40 DST=104.18.25.232 PROTO=TCP SPT=46348 DPT=443 SYN
```

Outbound HTTPS from a pod was being dropped. Comparing the config to the rules FireHOL actually generated (`iptables-legacy -S | grep pods2world`) showed why: while changing the Traefik ports, the `route "http https"` line in `pods2world` had been replaced by the Traefik rule, so pods could only reach ports 53, 8000 and 8443. After restoring the line, the logs confirmed the fix:

```
[RDAP] INFO: RDAP DNS data updated successfully. Number of services: 594
```

## Resilience testing

The manifest originally pinned `louislam/uptime-kuma:1`. On first access, Uptime Kuma warned that this was not a recommended tag and pointed to the supported version tags, so the manifest was updated to the recommended 2.x tag and reapplied.

The rollout test then tried to move from 2.x to `1.23.16`, which turned out to be a **downgrade across a database schema migration**. Uptime Kuma 2 migrates its SQLite schema on first start, and 1.x does not understand the new schema. The rollout took a long time to report success, and it was immediately rolled back:

```bash
kubectl -n uptime-kuma set image deploy/uptime-kuma uptime-kuma=louislam/uptime-kuma:1.23.16
kubectl -n uptime-kuma rollout status deploy/uptime-kuma
kubectl -n uptime-kuma rollout history deploy/uptime-kuma
kubectl -n uptime-kuma rollout undo deploy/uptime-kuma
```

The undo produced a warning worth understanding:

```
Warning: resource deployments/uptime-kuma was previously managed with 'kubectl apply'.
Rolling back will not update the kubectl.kubernetes.io/last-applied-configuration annotation...
```

`rollout undo` changes the live object but not the annotation `kubectl apply` uses for its three-way diff. Since the rollback landed on the same image as the manifest, a single `kubectl apply -f uptime-kuma.yaml` brought the two back in sync. The rollout history also showed no change cause; `--record` is deprecated, so causes are now set with `kubectl annotate ... kubernetes.io/change-cause=...`.

After the rollback, the logs showed the 2.x release starting cleanly and connecting to its database with no migration errors. Pods are restarted with `kubectl rollout restart` rather than deleting them by hand, so the restart is recorded on the deployment.

## Lessons learned

- When every system pod fails at once, check the network path before checking the pods.
- Mixing iptables-legacy and iptables-nft is legal, but both rule sets apply. Check both.
- Firewall counters are faster than logs. Watching which drop rule increments points straight at the problem.
- Connection tracking can make a broken firewall look healthy. Force new connections when testing rules.
- A single hostname cannot share a port with another service when the load balancer works at the iptables level, and binding the other service to loopback does not protect it. Check `ss -ltnp` before picking ports.
- Logging only what the firewall is about to drop beats logging everything.
- Read the rules the firewall generated, not just the config you think you wrote.
- Never roll back across a schema migration, and back up the volume before changing versions. Git, not `rollout undo`, is the source of truth.
