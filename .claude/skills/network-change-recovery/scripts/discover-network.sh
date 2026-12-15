#!/usr/bin/env bash
# Read-only discovery of every IP the HomeLab cluster depends on.
# No hardcoded addresses: everything is derived at runtime.
set -uo pipefail

echo "=== Nodes ==="
kubectl get nodes -o wide --no-headers | awk '{printf "%-40s %-16s %s\n", $1, $2, $6}'

CP_IP=$(kubectl get nodes -o wide --no-headers | awk '/control-plane/{print $6}' | head -1)
echo
echo "Control-plane InternalIP : ${CP_IP:-<none>}"

echo
echo "=== Traefik LoadBalancer ==="
kubectl get svc -n kube-system traefik --no-headers 2>/dev/null || true
LB_IP=$(kubectl get svc -n kube-system traefik -o jsonpath='{.status.loadBalancer.ingress[0].ip}' 2>/dev/null || true)
echo "Traefik LB IP            : ${LB_IP:-<none>}"

echo
echo "=== Ingress hostnames ==="
kubectl get ingress -A -o jsonpath='{range .items[*]}{range .spec.rules[*]}{.host}{"\n"}{end}{end}' 2>/dev/null | sort -u | grep -v '^$'

SSH_USER="${SSH_USER:-$USER}"

ssh_node() {
  # $1 = node name, $2 = node IP. Try the bare hostname first, then user@ip.
  local n="$1" ip="$2"
  if ssh -o BatchMode=yes -o ConnectTimeout=3 "$n" true 2>/dev/null; then echo "$n"; return 0; fi
  if ssh -o BatchMode=yes -o ConnectTimeout=3 "${SSH_USER}@${ip}" true 2>/dev/null; then echo "${SSH_USER}@${ip}"; return 0; fi
  return 1
}

echo
echo "=== k3s agent server URL on every node ==="
kubectl get nodes -o custom-columns='N:.metadata.name,IP:.status.addresses[?(@.type=="InternalIP")].address' --no-headers 2>/dev/null \
| while read -r n ip; do
  target=$(ssh_node "$n" "$ip" || true)
  if [ -z "$target" ]; then
    printf "%-40s %-16s <ssh unreachable - run: ssh %s@%s>\n" "$n" "$ip" "$SSH_USER" "$ip"
    continue
  fi
  url=$(ssh -o BatchMode=yes "$target" "grep -h K3S_URL /etc/systemd/system/k3s-agent.service.env 2>/dev/null" 2>/dev/null || echo "<none>")
  printf "%-40s %-16s %s\n" "$n" "$ip" "$url"
done

echo
echo "=== coredns-custom (internal DNS overrides) ==="
kubectl -n kube-system get cm coredns-custom -o jsonpath='{.data}' 2>/dev/null | tr ',' '\n' || echo "<none>"

echo
echo "=== Tailscale (if installed) ==="
kubectl get nodes -o custom-columns='N:.metadata.name,IP:.status.addresses[?(@.type=="InternalIP")].address' --no-headers 2>/dev/null \
| while read -r n ip; do
  target=$(ssh_node "$n" "$ip" || true)
  if [ -z "$target" ]; then
    printf "%-40s <ssh unreachable>\n" "$n"
    continue
  fi
  out=$(ssh -o BatchMode=yes "$target" "tailscale ip -4 2>/dev/null || tailscale status 2>/dev/null | head -1 || echo '<not installed>'" 2>/dev/null)
  printf "%-40s %s\n" "$n" "${out:-<not installed>}"
done

echo
echo "Export for later steps:"
echo "  CP_IP=${CP_IP:-}"
echo "  LB_IP=${LB_IP:-}"
