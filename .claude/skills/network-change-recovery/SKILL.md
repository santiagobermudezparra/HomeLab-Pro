---
name: network-change-recovery
description: Full recovery runbook for the HomeLab K3s cluster after ANY network change (new house, new router, new subnet, DHCP re-lease, VPN change). Use this skill when the user says "I moved house", "new network", "IPs changed", "services are down after the move", "nodes NotReady", "status page is all red", "cluster DNS is broken", "pods stuck terminating after the move". Contains zero hardcoded IPs - every address is discovered at runtime.
compatibility: kubectl, ssh, git, bash
---

# Network Change Recovery (HomeLab K3s)

## Golden rules

1. **Never hardcode an IP.** This repo is public on GitHub. Every address is discovered with `scripts/discover-network.sh` or exported as a shell variable.
2. **Never delete data.** Only ephemeral objects (pods, CiliumEndpoints, stale VolumeAttachments) are ever removed. PVCs, Longhorn replicas and databases are never touched.
3. **Work in order.** Steps 1-4 fix the cluster, 5-7 the workloads, 8 DNS, 9 verification. Skipping order is what made the last move take days.

## Why this keeps breaking (root causes learned the hard way)

| # | Symptom | Root cause | Fix |
|---|---------|------------|-----|
| 1 | Worker nodes `NotReady` | `K3S_URL` in `/etc/systemd/system/k3s-agent.service.env` still points at the old control-plane IP | Repoint to the new control-plane IP (or a Tailscale name) |
| 2 | `*.<domain>` unreachable from inside the cluster | `kube-system/coredns-custom` `hosts` block still maps the domains to the old Traefik IP | Regenerate the hosts block from the live Traefik LoadBalancer IP |
| 3 | Pods cannot reach other pods / DNS timeouts inside pods | Cilium DaemonSet pods kept their **old pod IP** after the node IP changed | Delete `cilium` + `cilium-envoy` pods (DaemonSet recreates them) |
| 4 | `endpoint sync cannot take ownership of CEP that is not local` | Stale `CiliumEndpoint` CRs still carry the old `hostIP` | `kubectl delete cep -A --all` (regenerated automatically, safe) |
| 5 | Flux cannot fetch GitHub (`github.com` DNS timeout) | Same DNS breakage as #2/#3 | Fix DNS first, then `flux reconcile` |
| 6 | Pods `Pending` with `Multi-Attach error` | Pods stuck `Terminating` for months still hold the RWO Longhorn volume | Force-delete the old pods, then clear stale VolumeAttachments |
| 7 | `driver name driver.longhorn.io not found` | `longhorn-csi-plugin` pods not ready on the worker | Restart the CSI plugin DaemonSet pods |
| 8 | App `CrashLoopBackOff` with `JavaScript heap out of memory` | Container memory limit too low for the current image | Raise limits + runtime heap flag in Git |

## Step 0 - Discover the network (no hardcoded IPs)

```bash
bash .claude/skills/network-change-recovery/scripts/discover-network.sh
```

It prints: node IPs, Traefik LoadBalancer IP, Tailscale IPs, the current
`coredns-custom` contents and the k3s agent server URL of every node.
Export what you need:

```bash
CP_IP=$(kubectl get nodes -o wide --no-headers | awk '/control-plane/{print $6}')
LB_IP=$(kubectl get svc -n kube-system traefik -o jsonpath='{.status.loadBalancer.ingress[0].ip}')
```

## Step 1 - Nodes Ready?

```bash
kubectl get nodes -o wide
```

If a worker is `NotReady`, on that worker:

```bash
grep K3S_URL /etc/systemd/system/k3s-agent.service.env
# fresh token comes from the control plane:
cat /var/lib/rancher/k3s/server/node-token
sudo sed -i.bak "s#K3S_URL=.*#K3S_URL=https://${CP_IP}:6443#" /etc/systemd/system/k3s-agent.service.env
sudo systemctl daemon-reload && sudo systemctl restart k3s-agent
journalctl -u k3s-agent -f
```

## Step 2 - Restart the CNI (stale pod IPs)

```bash
kubectl -n kube-system delete pod -l k8s-app=cilium --wait=0
kubectl -n kube-system delete pod -l k8s-app=cilium-envoy --wait=0
kubectl -n kube-system get pods -l k8s-app=cilium -o wide   # wait until all Ready
```

Verify pod-to-pod routing across nodes:

```bash
kubectl run nettest --rm -it --image=busybox --restart=Never -- sh -c 'nslookup kubernetes.default'
```

## Step 3 - Clear stale CiliumEndpoints

```bash
kubectl delete cep -A --wait=0
```

Safe: the agent rebuilds every CEP within seconds. Check afterwards:

```bash
kubectl get cep -A -o custom-columns='NS:.metadata.namespace,HIP:.status.hostIPs'
```

## Step 4 - Fix cluster DNS (coredns-custom)

```bash
kubectl -n kube-system get cm coredns-custom -o jsonpath='{.data}'
bash .claude/skills/network-change-recovery/scripts/fix-coredns.sh
```

`fix-coredns.sh` rewrites the `hosts` block using the **live** Traefik LoadBalancer IP,
so it can never go stale again, then restarts CoreDNS.

## Step 5 - Clear stuck pods holding Longhorn volumes

```bash
kubectl get pods -A --no-headers | awk '$4=="Terminating" {print $1, $2}' \
  | while read ns p; do kubectl delete pod -n "$ns" "$p" --force --grace-period=0; done
kubectl -n longhorn-system delete pod -l app=longhorn-csi-plugin --wait=0
kubectl get volumeattachments -o custom-columns='N:.metadata.name,NODE:.spec.nodeName,PVC:.spec.source.persistentVolumeClaim.name'
```

If a volume is `Multi-Attach`-blocked, delete only the VolumeAttachment whose
`nodeName` is **not** the node running the pod. Never delete the PVC or the Longhorn volume CR.

## Step 6 - Let Flux re-apply GitOps

```bash
flux reconcile source git flux-system
flux reconcile kustomization flux-system --with-source
kubectl -n flux-system get kustomizations
```

Flux needs working DNS (step 4) before it can resolve `github.com`.

## Step 7 - Verify workloads

```bash
kubectl get pods -A | grep -vE 'Running|Completed'
bash .claude/skills/network-change-recovery/scripts/verify-services.sh
```

Gatus is the source of truth for the exposed endpoints:

```bash
kubectl -n gatus logs deploy/gatus --tail=40 | grep -E 'success=(true|false)'
```

## Step 8 - External DNS

- **Cloudflare Tunnel apps** are IP-independent - they only need the tunnel to reconnect.
- **Traefik/Ingress apps** need, after every move:
  1. Pi-hole Local DNS records -> new Traefik IP (web UI or `pihole` CLI on the Pi-hole pod),
  2. Cloudflare A records for the domain if they still hold the old IP
     (use a Cloudflare API token from the environment - never commit it),
  3. `kube-system/coredns-custom` (step 4) for clients inside the cluster.
- **Router:** give the servers DHCP reservations so the next move is a no-op.

## Step 9 - Make the next move boring (prevention)

1. **Tailscale on every node**, MagicDNS on, key expiry disabled for the cluster nodes.
2. **Name the control plane, not the IP**: `K3S_URL=https://<cp-hostname>.<tailnet>.ts.net:6443`
   and add that hostname to `tls-san` on the server. An IP change can then never orphan the agents.
3. **Keep the data plane on the LAN** - do not set `node-ip` to the Tailscale address,
   or every Longhorn replica tunnels and replication crawls.
4. **DHCP reservations / static leases** for every node.
5. **Snapshot before you unplug anything**:
   ```bash
   k3s etcd-snapshot save --name pre-move
   cp /var/lib/rancher/k3s/server/db/snapshots/pre-move.db ~/backups/
   ```
   plus a Longhorn backup of the volumes to an off-site target.
6. **Never commit secrets**: the repo is public. The age identity, private keys and any
   decrypted secret stay untracked (`.gitignore`). Only sops-encrypted YAML belongs in Git.
7. Run `scripts/recover-cluster.sh` after any network change, even a router swap.

## Scripts

| Script | Purpose |
|--------|---------|
| `scripts/discover-network.sh` | Print every IP the cluster depends on (read-only) |
| `scripts/fix-coredns.sh` | Rewrite `coredns-custom` from the live Traefik LB IP |
| `scripts/recover-cluster.sh` | Steps 2-6 in one go (CNI, CEPs, DNS, stuck pods, Flux) |
| `scripts/verify-services.sh` | Pod health + Gatus + curl every ingress host |
