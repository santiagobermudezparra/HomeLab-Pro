# Phase 02 — Fill what is missing (planning only, no prose yet)

Candidate gaps, to be confirmed against Phase 01 audit before any of it is written:

| # | Gap | Why it matters | Priority |
|---|-----|----------------|----------|
| 1 | Consistency models beyond eventual: linearizability, causal, monotonic reads | readers confuse "eventual" with "weak" | P0 |
| 2 | Consensus in practice: Raft/Paxos operational failure modes, split brain, quorum loss | DDIA explains theory, not ops | P0 |
| 3 | Distributed transactions: Saga, outbox, idempotency keys, exactly-once myths | most production systems get this wrong | P0 |
| 4 | Backpressure and flow control | absent from DDIA, central to streaming | P0 |
| 5 | Stream processing semantics: watermark, late data, reprocessing | Flink/Kafka gap | P1 |
| 6 | Schema evolution & contract testing (Avro/Protobuf/JSON Schema) | day-2 pain | P1 |
| 7 | Capacity planning + cost modelling (storage, IOPS, egress) | "data-intensive" includes $ | P1 |
| 8 | Observability: SLOs, error budgets, cardinality-aware metrics | ops realism | P1 |
| 9 | Failure-injection & restore testing (this homelab drill is a live case study) | proven > asserted | P1 |
| 10 | Multi-region: latency budget, data gravity, regulatory residency | 2020s requirement | P1 |
| 11 | Hot spots / skew, and how to detect and rebalance | real clusters | P2 |
| 12 | Cache correctness: invalidation, stampede, negative caching | classic bug farm | P2 |
| 13 | Columnar/analytic layouts, object stores, lakehouse table formats | modern storage | P2 |
| 14 | Privacy, retention, deletion propagation (GDPR "delete" in a replica set) | compliance | P2 |
| 15 | Security: authn/authz at data layer, key rotation, encryption at rest/in use | often skipped | P2 |

Rules for this phase
- Planning only. No chapter prose until Phase 01 audit lands and priorities are confirmed.
- Each accepted gap becomes its own sub-phase with: learning objectives, 1 runnable example,
  1 exercise, 1 "how this failed in production" anecdote.
- Reuse the homelab (CNPG + R2 + n8n) as the recurring lab environment; every example must be
  reproducible there.

Exit criteria: sub-phases written with objectives/examples/exercises; nothing implemented yet.
