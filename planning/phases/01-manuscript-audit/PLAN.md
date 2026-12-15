# Phase 01 — Manuscript audit (read-only, no writing)

Goal: establish ground truth about what the "Designing Data-Intensive Applications" companion
manuscript already covers, so Phase 02 only adds what is genuinely missing.

No manuscript exists in this workspace, so the first task is to locate it.

Tasks
1. Locate the manuscript (repo / node path / Drive). Record path + commit SHA.
2. Inventory chapters and per-chapter: topic coverage, code examples, exercises, figures.
3. Score each chapter 0-5 on: correctness, depth, runnable examples, citations, freshness
   (post-2020 material).
4. Produce `AUDIT.md`: table of chapter -> topics -> gaps -> priority.
5. Hand off to Phase 02 with an explicit "do not touch" list.

Exit criteria: `AUDIT.md` committed; every gap has a priority (P0/P1/P2) and a one-line rationale.
