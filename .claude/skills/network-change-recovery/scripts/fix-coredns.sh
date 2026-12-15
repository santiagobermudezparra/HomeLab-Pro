#!/usr/bin/env bash
# Rewrite kube-system/coredns-custom so the ingress hostnames resolve to the LIVE
# Traefik LoadBalancer IP. Nothing is hardcoded - the IPs come from the cluster.
set -euo pipefail

LB_IP=$(kubectl get svc -n kube-system traefik -o jsonpath='{.status.loadBalancer.ingress[0].ip}')
if [ -z "${LB_IP}" ]; then
  echo "ERROR: no Traefik LoadBalancer IP found - fix the nodes first" >&2
  exit 1
fi

DOMAIN="${DNS_DOMAIN:-watarystack.org}"
echo "Traefik LB IP: ${LB_IP}   domain: ${DOMAIN}"

HOSTS=$(kubectl get ingress -A -o jsonpath='{range .items[*]}{range .spec.rules[*]}{.host}{"\n"}{end}{end}' \
         | sort -u | grep -v '^$')
if [ -z "${HOSTS}" ]; then
  echo "ERROR: no ingress hosts found" >&2
  exit 1
fi

BACKUP=$(mktemp /tmp/coredns-custom.XXXX.yaml)
kubectl -n kube-system get cm coredns-custom -o yaml > "${BACKUP}" 2>/dev/null || true
echo "Backup written to ${BACKUP}"

BLOCK=$(printf '%s\n' "${HOSTS}" | awk -v ip="${LB_IP}" '{printf "    %s %s\n", ip, $0}')

BLOCKED_NS=$(printf '%s\n' "${DOMAIN}" | tr '.' '-')

cat <<EOF | kubectl apply -f -
apiVersion: v1
kind: ConfigMap
metadata:
  name: coredns-custom
  namespace: kube-system
data:
  ${BLOCKED_NS}.server: |
    ${DOMAIN}:53 {
      errors
      hosts {
${BLOCK}
        fallthrough
      }
      forward . 8.8.8.8 1.1.1.1
    }
EOF

kubectl -n kube-system rollout restart deploy/coredns
kubectl -n kube-system rollout status deploy/coredns --timeout=120s || true

echo "Verifying cluster DNS:"
FIRST=$(printf '%s\n' "${HOSTS}" | head -1)
kubectl run dnscheck --rm -i --restart=never --image=busybox:1.36 --restart=Never -- \
  sh -c "nslookup ${FIRST}" || true
