# AGENTS.md - Project Guidelines

## Project Overview
- **Tech Stack**: <fill during init>
- **Directory Layout**: <fill during init>

## Verified Commands
- **Install**: `<fill during init>`
- **Build**: `<fill during init>`
- **Test**: `<fill during init>`
- **Lint / Typecheck**: `<fill during init>`

## Coding Conventions
- Follow existing codebase conventions and keep diffs minimal and scoped to the task.
- Never commit directly to `main` without user confirmation.
- Never commit secrets or `.env` files.

---

## Dual-Agent Mutual Review Protocol (Antigravity + Codex)

This repository uses the `dual-agent-review` workflow for mutual supervision between two coding agents.

- **State Files (gitignored)**:
  - `.dual-review/PLAN.md` — current task design and verification plan.
  - `.dual-review/REVIEW.md` — workflow state header, verification evidence, findings, and responses.
- **Single Writer Rule**: Only the active **Author** may modify source, test, or config files. The **Reviewer** is strictly read-only on project files and writes only to `.dual-review/REVIEW.md`.
- **Evidence First**: Author must run project tests/checks and paste exact commands + results into `.dual-review/REVIEW.md` before requesting review.
- **Honest Pushback**: Author must verify each finding against the codebase; mark valid fixes `[FIXED]` and mistaken/out-of-scope suggestions `[PUSHBACK]` with technical evidence.
- **2-Round Cap**: Each review stage runs at most 2 rounds; remaining `P0` disagreements are escalated to the user in `.dual-review/REVIEW.md`.
- **Final Narrative Owned by Gemini**: All final output narrative and prose text (final reports, summaries, documentation/README prose, articles, changelogs, PR descriptions, and user-facing written deliverables) MUST be written by the **Gemini model (Antigravity)**. Codex should output code, verification results, or concise structured technical points, leaving all final narrative writing and polishing to Gemini.
