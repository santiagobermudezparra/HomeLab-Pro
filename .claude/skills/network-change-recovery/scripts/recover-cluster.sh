#!/usr/bin/env bash
# One-shot recovery after a network change. Removes ONLY ephemeral objects
# (pods, CiliumEndpoints, stale VolumeAttachments). Never touches PVCs or data.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

echo "### 1/6 nodes"
kubectl get nodes -o wide

echo "### 2/6 restart CNI (stale pod IPs)"
kubectl -n kube-system delete pod -l k8s-app=cilium --wait=0 >/dev/null 2>&1 || true
kubectl -n kube-system delete pod -l k8s-app=cilium-envoy --wait=0 >/dev/null 2>&1 || true
kubectl -n kube-system wait --for=condition=Ready pod -l k8s-app=cilium --timeout=180s >/dev/null 2>&1 || true

echo "### 3/6 drop stale CiliumEndpoints"
kubectl delete cep -A --wait=0 >/dev/null 2>&1 || true

echo "### 4/6 cluster DNS"
bash "${SCRIPT_DIR}/fix-coredns.sh"

echo "### 5/6 stuck pods + Longhorn CSI"
kubectl get pods -A --no-headers | awk '$4=="Terminating" {print $1, $2}' \
  | while read -r ns p; do kubectl delete pod -n "${ns}" "${p}" --force --grace-period=0 >/dev/null 2>&1 || true; done
kubectl -n longhorn-system delete pod -l app=longhorn-csi-plugin --wait=0 >/dev/null 2>&1 || true
sleep 30
kubectl get pods -A --no-headers | awk '$4=="Pending" {print $1, $2, $5}' | head -20

echo "### 6/6 Flux"
flux reconcile source git flux-system >/dev/null 2>&1 || true
flux reconcile kustomization flux-system --with-source >/dev/null 2>&1 || true
kubectl -n flux-system get kustomizations

echo
echo "### Remaining non-running pods"
kubectl get pods -A --no-headers | grep -vE 'Running|Completed' || echo "none"
