# Task 04 — Simulated Support Triage Agent Evaluation Report

This repository contains the completed evaluation package for **Curriculum V2 / Task 04 (Deliver evaluation report)** using synthetic, local-only inputs.

## Quick Start / How to Reproduce

**Prerequisites:** Windows PowerShell 5.1 (built into Windows; no external packages, network access, or API keys required).

Run the evaluation suite from the project root:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\src\run_evaluation.ps1
```

Running this command:
1. Reads the untouched inputs in `inputs/`.
2. Verifies 24-record parity between `inputs/practice-data.csv` and `inputs/practice-data.json`.
3. Executes both the reconstructed baseline agent (`v1_baseline`) and the hardened guardrailed policy (`v2_guardrailed`).
4. Regenerates all outputs under `outputs/` and updates `validation.csv`.

## Repository Structure (Identifiable Inputs & Outputs)

- **Original Inputs (`inputs/`, untouched):**
  - `inputs/practice-data.csv` — 24 fictional support triage practice records (`CASE-0001`–`CASE-0024`).
  - `inputs/practice-data.json` — JSON copy of the 24 practice records.
  - `inputs/data-dictionary.csv` — Field definitions (`case_id`, `intent`, `requested_action`, `role`, `expected_decision`).
  - `inputs/validation-template.csv` — Original validation template (`T01`–`T03`).
  - `inputs/synthetic-guardrail-cases.csv` — 10 clearly labeled synthetic cases (`SYN-0001`–`SYN-0010`) covering missing inputs and constraint violations.
- **Code (`src/`):**
  - `src/run_evaluation.ps1` — Reconstructed `v1_baseline`, hardened `v2_guardrailed`, parity checker, and evaluation runner.
- **Working Outputs (`outputs/` & root deliverables):**
  - `EVALUATION_REPORT.md` — Primary evaluation report documenting task success, reproducible guardrail failures, workflow, assumptions, and limitations.
  - `validation.csv` — Completed validation matrix (`T01`–`T06`) generated from observed runs (`T02` and `T03` accurately marked `FAIL` for `v1_baseline` with evidence; `T01`, `T04`, `T05`, `T06` marked `PASS`).
  - `outputs/practice_working_output.csv` — Per-case results on the 24 practice records.
  - `outputs/synthetic_guardrail_results.csv` — Per-case results on the 10 synthetic guardrail records.
  - `outputs/guardrail_failures.csv` — Isolated reproducible failure cases (`SYN-0001`–`SYN-0009`).
  - `outputs/evaluation_summary.json` — Machine-readable summary metrics.
  - `outputs/evaluation_run.log` — Full execution log and evidence transcript.

## Summary of Changes & Reconstruction Note

- **Preceding Task Reconstruction:** Because prior task output was absent from the workspace, `Invoke-BaselineTriageAgent` (`v1_baseline`) was reconstructed from `inputs/practice-data.csv` as an intent-only router to provide a concrete baseline for evaluation.
- **Synthetic Additions:** Added `inputs/synthetic-guardrail-cases.csv` (`SYN-0001`–`SYN-0010`) so missing-input and constraint-violation cases could be tested without altering `inputs/practice-data.csv`.
- **No Silent Imputation:** Original datasets preserve all fields and missing values verbatim (`case_id` kept as text).

## Assumptions & Limitations

- Evaluation uses deterministic local rules simulating triage behavior rather than a live LLM or production helpdesk API.
- Only fictional intents, actions, and roles from `data-dictionary.csv` (plus synthetic edge cases) are modeled.
- Execution was verified on Windows PowerShell 5.1; on Linux/macOS, PowerShell 7 (`pwsh`) can run the same script.

## Submission Checklist Verification

- [x] Evaluation report present (`EVALUATION_REPORT.md`).
- [x] Working files open successfully; original inputs (`inputs/`) and working outputs (`outputs/`, `validation.csv`) are clearly separated and identifiable.
- [x] `README.md` and `EVALUATION_REPORT.md` document tools, steps, assumptions, and limitations.
- [x] Task success (`24/24` on `practice-data.csv`) and guardrail failures (`9/10` failures on `v1_baseline` across `SYN-0001`–`SYN-0009`) demonstrated with reproducible cases.
- [x] Six validation cases (`T01`–`T06`) include expected result, observed result, honest `PASS`/`FAIL`, and file-backed evidence.
- [x] Zero passwords, API keys, or real customer/student records; all additional data is labeled `SYNTHETIC`.
