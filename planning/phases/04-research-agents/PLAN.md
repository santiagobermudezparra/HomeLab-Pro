# Research-backed plan: DDIA 2E companion practice track

## Ground truth established (2026-12-15)
- **DDIA 2nd edition is real and out**: *Designing Data-Intensive Applications, 2nd Edition*,
  Martin Kleppmann + **Chris Riccomini**, O'Reilly, **March 2026**, 670 pages,
  ISBN 9781098119065 (paper) / 9781098119027 (ebook) / 9781098119058 (O'Reilly platform).
  Confirmed on martinkl.com (post dated 2026-03-24) and the O'Reilly catalog.
  Implication: any "what's missing" plan must be written **against 2E's structure**, not 1E's.
  2E keeps the fundamentals and adds modern tooling, cloud service design, and a stated goal of
  bridging "distributed systems theory and practical engineering" (Jay Kreps blurb).
- The 1E-shaped gap list (linearizability, Raft ops, Saga/outbox, backpressure, watermarks,
  schema evolution, capacity/cost, SLOs, failure injection, multi-region, skew, cache
  correctness, lakehouse formats, GDPR delete, data-layer security) is still the right
  *practice* agenda, because 2E is a book — the missing thing is a **runnable lab** that
  forces a reader to break and repair these systems.
- Exactly-once remains a live footgun in 2026 literature: multiple 2026 write-ups document
  Flink + Kafka transactions still breaking at sinks, with fixes resting on idempotent writes
  and outbox patterns rather than "exactly-once" being delivered end to end.

## What "agents for investigation" means here, concretely
gsd-pi runs sub-agents (orchestrator + worker modes). Three investigation tracks, each with a
deliverable and a stop condition:

| Track | Agents | Deliverable | Stop when |
|---|---|---|---|
| A. Manuscript/2E audit | 1 planner + 2 readers | `AUDIT.md`: chapter -> topics -> gaps -> P0/P1/P2 | every gap has a priority + one-line rationale |
| B. Homelab as lab | 1 planner + 1 executor (kubectl over SSH) | `LAB.md`: 12 reproducible failure exercises | each exercise has a pass/fail assertion that actually runs |
| C. Exactly-once / consistency deep dive | 2 researchers + 1 critic | `EVIDENCE.md`: claims vs. primary sources | each claim cites a primary source (Kafka/Flink docs, not blogs) |

## Phase 04A — Lab exercises derived from this homelab (real, already proven)
These are not hypothetical; they came out of today's work and each has an assertion:

1. **Backup config is not a backup.** `.spec.backup` present does NOT restore. CNPG 1.24.1 needs
   `bootstrap.recovery` + `externalClusters`. Assertion: restored cluster row counts == prod baseline.
   *Proven today*: tables=207, credentials=4, users=2, 23 MB, matched exactly.
2. **Scheduled backup status can wedge.** `status.nextScheduleTime` stuck in the past; the failed
   run's error was `can't execute backup ... proxy error ... :10250, code 502` (kubelet exec proxy).
   Restarting the operator did NOT clear it; **recreating the ScheduledBackup did**.
   Assertion: a Backup object appears and reaches `completed` without human intervention.
3. **CI image naming is an auth boundary.** GHCR rejects `GITHUB_TOKEN` pushes when the package is
   not linked to the repo. Fix: name packages `<repo>-<image>`. Assertion: workflow run = success.
   *Proven today*: run 49622836087, 38s, success; deployment 2/2 Running.
4. **Free-space budget for backup retention.** 10 GB must stay free; retention windows are a
   policy decision, not a default. Assertion: `df` floor holds after N backups.
5. **Node IP drift breaks exec-based tooling.** Nodes moved 192.168.68.x -> 192.168.0.x; anything
   hardcoding an old IP (kubelet exec, barman endpoints) fails confusingly.

## Phase 04B — Book-shape recommendation
Write the companion as **lab-first, chapter-anchored**: each 2E chapter gets 1-2 exercises from
Phase 04A plus one "how this failed in production" case. Do not re-explain 2E's theory; the book
already does that better than any companion can.

## Execution order
1. Set `LLAMA_API_KEY` (one command, see README) so gsd can call the local Qwen model.
2. Run track A first (audit) — it decides everything else.
3. Run track B in parallel (it needs no LLM beyond planning; it runs kubectl over SSH).
4. Track C last, with the critic agent enforcing primary-source citations.
