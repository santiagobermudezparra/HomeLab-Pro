#!/usr/bin/env bash
# Verify every exposed service. Read-only.
set -uo pipefail

echo "=== Pods not running ==="
kubectl get pods -A --no-headers | grep -vE 'Running|Completed' || echo "all good"

echo
echo "=== Gatus ==="
GP=$(kubectl -n gatus get pods --no-headers 2>/dev/null | awk 'NR==1{print $1}')
if [ -n "${GP}" ]; then
  kubectl -n gatus logs "${GP}" --tail=300 2>/dev/null \
    | grep -oE 'endpoint=[^;]+; success=(true|false)' | sort -u | sed 's/endpoint=//'
fi

echo
echo "=== Ingress hosts (curl through the Traefik LB) ==="
LB_IP=$(kubectl get svc -n kube-system traefik -o jsonpath='{.status.loadBalancer.ingress[0].ip}')
for h in $(kubectl get ingress -A -o jsonpath='{range .items[*]}{range .spec.rules[*]}{.host}{"\n"}{end}{end}' | sort -u | grep -v '^$'); do
  code=$(curl -sk -o /dev/null -w '%{http_code}' --max-time 8 \
           --resolve "${h}:443:${LB_IP}" --resolve "${h}:80:${LB_IP}" "https://${h}/" 2>/dev/null || echo "000")
  printf "%-45s %s\n" "${h}" "${code}"
done

echo
echo "=== Longhorn nodes ==="
kubectl get nodes.longhorn.io -o custom-columns='NAME:.metadata.name,READY:.status.conditions[?(@.type=="Ready")].status' --no-headers 2>/dev/null || echo "n/a"
