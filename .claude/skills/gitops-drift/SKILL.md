---
name: gitops-drift
description: Use this skill when a live cluster change gets reverted by FluxCD — "I patched the secret and it disappeared", "my change was undone", "flux keeps overwriting my edit", "rollout restart did nothing", or when editing SOPS-encrypted secrets in the HomeLab-Pro repo. Covers the safe edit loop and the age key.
compatibility: kubectl, flux, sops, git, age
---

# GitOps Drift — making changes that survive

## The rule

FluxCD owns the cluster. Anything you change with `kubectl` will be reverted at the next reconcile
(and may roll the deployment back with it). Change Git, then reconcile.

## Safe secret edit loop

```bash
cd ~/projects/HomeLab-Pro
export SOPS_AGE_KEY_FILE=~/projects/HomeLab-Pro/age.agekey   # gitignored, NOT in the repo
cp apps/staging/<app>/secret.yaml /tmp/secret.bak

sops --config clusters/staging/.sops.yaml --decrypt-in-place apps/staging/<app>/secret.yaml
# edit: data.<KEY> must be the BASE64 of the value

sops --config clusters/staging/.sops.yaml --encrypt-in-place apps/staging/<app>/secret.yaml
git add apps/staging/<app>/secret.yaml
git commit -m "fix(<app>): <what>" && git push

flux reconcile source git flux-system
flux reconcile kustomization apps --with-source
kubectl -n <ns> delete pod -l app=<app>     # delete the pod; do NOT rollout restart
```

## Gotchas that have actually bitten here

- **Base64.** `data:` values are base64. Writing a raw string means Kubernetes base64-decodes
  garbage. Verify: `kubectl -n <ns> get secret <name> -o jsonpath='{.data.<KEY>}' | base64 -d`.
- **`rollout restart` is undone by Git.** It creates a new ReplicaSet that Flux scales back down.
  Delete pods instead, and make the restart happen via a committed change (e.g. an annotation).
- **The age key is a single point of failure.** It lives on the control plane only. If that machine
  dies, every secret is unrecoverable. Keep an off-box copy.
- **Env in the repo is not the env in the cluster.** `~/projects/xmplaylist/.env` is a dev
  convenience copy; the cluster reads `secret/` + `configmap/` from Git.

## Check for drift before you believe a fix

```bash
flux diff kustomization apps --kind Secret/<name>/<namespace>
kubectl -n <ns> get deploy <app> -o jsonpath='{.spec.template.spec.containers[0].env}' | tr ',' '\n'
```
