# Phase 15 Research — DDIA applied to HomeLab-Pro

**Date:** 2026-12-16
**Lens:** *Designing Data-Intensive Applications*, Martin Kleppmann (O'Reilly, 2017)

## Why this phase exists

The house move broke the cluster in a very specific way: data survived, but **state that lives
outside Git and outside the backup pipeline was silently lost or invalidated** — the n8n database
state, the Cloudflare/DB backup job, and a Spotify refresh token that Spotify had revoked. None of
those failures were visible in Git, and none were detected until a human clicked a button.

DDIA's framing is useful here because most of these are *operational* failures dressed up as
*code* failures: the system's correctness depends on state we do not model, verify, or observe.

## Findings mapped to the book

### 1. Reliability is a property of the whole system, not the component (Ch. 1)

Kleppmann's test: "can we avoid failure?" — fault, hardware error, software error, **asynchrony,
pause, and correlated failure** (the same mistake across the whole system).

| Failure mode | Current state | Gap |
|---|---|---|
| Single node loss | Longhorn replicated (3 nodes), workloads spread across workers | Good — validated in phases 06-08 |
| Whole-cluster loss / disk loss | Velero -> R2 | **Unverified**: no drill has proven a restore |
| App-level data loss | n8n DB dump existed; the restore path was never exercised and data was in fact lost | **Gap** — backups exist, restore does not |
| External dependency loss | Spotify refresh token revoked mid-flight; app stayed "green" while broken | **Gap** — no liveness signal for external creds |
| Network/topology change | Cloudflare Tunnel + DNS + Pi-hole; IPs hardcoded in several places | **Gap** — see phase 15-04 |

The recurring theme: **every "backup" is an unverified claim until a restore is rehearsed.**

### 2. Derivable data should be regenerated, not backed up (Ch. 7 / Ch. 4)

DDIA distinguishes data that is *source of truth* from data that is a *derived dataset*.
For this cluster:

- **Source of truth:** the Git repo (declared state), Longhorn replicas, Velero+R2 archives, and
  the secrets in SOPS.
- **Derived / rebuildable:** n8n workflow *executions* history, Loki log chunks, Prometheus TSDB
  (beyond retention), xm-spotify-sync's playlist (fully regenerable from the XM station API),
  cached Spotify tokens.

Implication: the restore priority order should be **Git -> databases -> rebuild derived**, and the
playlist sync being *idempotent by construction* (clear + re-add) is exactly the right pattern.
The n8n failure was worse because executions history is derived but the *users/credentials/
settings* rows are not — they were the part that got lost.

### 3. Truth is in the Git repo; imperative edits are lies (Ch. 2 — duplication and drift)

Observed directly on 2026-12-15: patching `secret/xm-spotify-sync-secret` with `kubectl` "worked"
and then Flux reconciled and reverted it, including rolling back the deployment. The system was
correct; the operator was wrong.

**Doctrine to encode:** never mutate cluster state imperatively. Every change goes through
`sops -> git -> commit -> push -> flux reconcile`. Where an emergency imperative change is
unavoidable, it must be followed by a Git commit that reproduces it, or it will be undone.

### 4. Reasoning about systems: observable > assertable (Ch. 8)

Gatus + Loki + Prometheus exist, but alerts mostly fire on *component* causes (pod not ready).
DDIA argues for monitoring **symptoms** (is the user's request succeeding?) rather than **causes**.
Concretely missing signals:

- backup age / last successful Velero snapshot / last successful R2 upload
- certificate expiry per hostname
- Cloudflare tunnel connector health
- external credential validity (Spotify token, XM API) — the app was 2/2 Ready while functionally dead
- Longhorn health and replica count per volume

### 5. Trust, but verify external state (Ch. 11 / operational)

The Spotify incident is a textbook case of *external mutable state*: the app stored a credential
that a third party could revoke without notifying us. The correct design is: detect the failure
class (`invalid_grant`) and surface it as an alert + a documented one-paste re-auth, not as a
silent `error: null` status.

### 6. Evolvability and encoding (Ch. 9 / Ch. 10)

- `:latest` image tags (CRIT-03, still open) are the classic "unversioned encoding" hazard: a
  pull is an unannounced schema migration. Pinning + Renovate is the fix already planned.
- SOPS + age is good, but the age key lives on the control plane only
  (`~/projects/HomeLab-Pro/age.agekey`, gitignored). **If that machine dies, the secrets are
  unrecoverable.** This is a single point of failure in the trust chain.

## Recommendation summary

Four stages, ordered by risk:

1. `15-01` — Prove the backup: Velero + DB restore drill, scheduled, with a written result.
2. `15-02` — Make GitOps the only path: doctrine, runbook, drift detection, secret-recovery backup.
3. `15-03` — Alert on symptoms: backup age, cert expiry, tunnel, external creds, Longhorn health.
4. `15-04` — Make topology changes survivable: no hardcoded IPs, documented move procedure,
   Tailscale as the stable identity layer.

## Open questions for the user

- Is the age key backed up anywhere off-box? (If not: 15-02 is the highest priority.)
- Is n8n's data now genuinely restored, or only partially? The drill will answer this.
- Do we want Prometheus alerts routed to Gatus/Gatus-only, or to an external notifier?
