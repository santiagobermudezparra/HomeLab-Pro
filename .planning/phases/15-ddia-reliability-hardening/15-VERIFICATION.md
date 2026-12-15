# Phase 15 — Verification

Run these and record the result. "Pass" means the command produced the expected evidence, not that
it exited 0.

## 15-01 Backup proof

```bash
velero backup get | head          # at least one Completed backup newer than 7 days
velero schedule get               # schedules exist and are not suspended
# Restore drill completed in a scratch namespace and was deleted afterwards
kubectl get restore -A
```
**Pass:** last successful backup < 7 days old AND one drill recorded in `15-01-SUMMARY.md`.

## 15-02 GitOps integrity

```bash
cd ~/projects/HomeLab-Pro && git status --porcelain        # clean
flux diff kustomization apps --kind Secret/xm-spotify-sync-secret/xm-spotify-sync  # no drift
SOPS_AGE_KEY_FILE=<off-box key> sops --decrypt apps/staging/xm-spotify-sync/secret.yaml | grep -c REFRESH_TOKEN  # >= 1
```
**Pass:** off-box key decrypts a real secret; no drift; no imperative-only changes outstanding.

## 15-03 Symptoms are observable

```bash
kubectl get prometheusrules -A
# Gatus: every endpoint green, or red with a reason
```
**Pass:** alerts exist for backup age, cert expiry, tunnel health, Longhorn health; one was
deliberately triggered and observed.

## 15-04 Topology resilience

```bash
grep -rnE '\b(192|10|172)\.[0-9]+\.[0-9]+\.[0-9]+' --include='*.yaml' apps/ clusters/ infrastructure/ monitoring/
kubectl get nodes -o wide
```
**Pass:** no LAN IP literals in live manifests; nodes Ready with expected IPs.

## Cluster-wide smoke test (run after any of the above)

```bash
kubectl get pods -A --no-headers | grep -vE 'Running|Completed'   # should be empty
kubectl get kustomizations -A --no-headers                        # Ready=True
curl -s -o /dev/null -w '%{http_code}\n' https://<each public host>/  # 200/302
```
