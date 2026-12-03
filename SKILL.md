---
name: dual-agent-review
description: >-
  Set up and run a structured mutual supervision and code-review workflow
  between Antigravity and OpenAI Codex (or any two coding agents) in the same
  repository. Supports zero-copy-paste Auto Mode (Antigravity invokes local
  Codex CLI headlessly in a read-only sandbox) as well as Manual Mode. Use when
  the user asks to initialize dual-agent review for a project, start a mutually
  reviewed task or plan, review another agent's plan or git diff, respond to
  review findings, swap author/reviewer roles, or advance the Antigravity +
  Codex review loop.
---

# Dual-Agent Mutual Review (Antigravity + Codex)

A structured workflow where **Antigravity** and **OpenAI Codex** supervise each other on the same repository through shared markdown handoff files and `git diff`.

- **Auto Mode (Default in Antigravity)**: Antigravity invokes the local official OpenAI Codex CLI (`codex exec -s read-only`) automatically via [invoke-codex.ps1](./scripts/invoke-codex.ps1) (Windows) or [invoke-codex.sh](./scripts/invoke-codex.sh) (macOS/Linux) — **zero manual copy-pasting** for the user.
- **Manual Mode (Fallback / User-Controlled)**: When Codex CLI is unavailable or not logged in, or when the user prefers driving both UIs manually, each agent updates `.dual-review/REVIEW.md` and outputs a 1-line copy-paste handoff prompt.

Match the user's language (default to Chinese when the user writes in Chinese) for `PLAN.md`, `REVIEW.md`, prompts, and summaries.

## Iron Rules

1. **Single Writer at a Time**: When acting as **Reviewer**, NEVER modify business code, tests, or config files. Reviewer only reads code, runs read-only checks, and writes review findings. In Auto Mode, Codex Reviewer is physically enforced read-only via `-Sandbox read-only`.
2. **Preserve Raw Counterpart Feedback (Anti-Bias Rule)**: In Auto Mode, NEVER edit or soften Codex's raw output files (`.dual-review/codex-*.md`). Copy every finding faithfully into `.dual-review/REVIEW.md` before writing Author responses.
3. **Verify, Never Sycophantically Agree**: Author must evaluate every finding against actual code and requirements. Fix valid issues and re-run tests (`[FIXED]`); push back with technical evidence (`[PUSHBACK]`) when feedback is mistaken or out of scope.
4. **2-Round Deadlock Cap**: Each review stage (`plan-review` and `code-review`) runs at most **2 rounds**. If any `P0` blocker remains disputed after Round 2, stop looping, summarize both sides faithfully under `## Escalated to User` in `.dual-review/REVIEW.md`, and ask the user to decide.
5. **Evidence Over Claims**: Every implementation or fix pass must log the exact test/lint/build commands executed and their real exit code / pass-fail output.
6. **Final Narrative Owned by Gemini**: All final output narrative and prose text (e.g., final summaries, audit reports, documentation/README prose, articles, changelogs, PR descriptions, and any user-facing written deliverables) MUST be written by the **Gemini model (Antigravity)**. Codex focuses on code, verification, and concise structured technical findings/bullets; even when roles are swapped (Codex as Author), Gemini authors and finalizes all final narrative text (while keeping raw `.dual-review/codex-*.md` review logs untouched for auditability).

## Files Managed by This Workflow

- `AGENTS.md` (repo root, tracked in Git): Shared project conventions + mutual review rules read by both Antigravity and Codex.
- `.dual-review/PLAN.md` (gitignored): Current task design, file plan, edge cases, and test plan.
- `.dual-review/REVIEW.md` (gitignored): Single source of truth for workflow state, diff target, verification evidence, findings, and responses.
- `.dual-review/codex-*.md` (gitignored, Auto Mode only): Exact untouched prompts sent to Codex and raw responses returned by Codex for full user auditability.

## Auto-Dispatch Router

First, inspect the workspace for `.dual-review/REVIEW.md` and read its **Status Header**.

### Detecting Auto Mode vs. Manual Mode (when running in Antigravity)
Unless the user explicitly requests `manual` / `手动模式`:
1. Run the fast preflight check (zero tokens):
   - Windows (PowerShell):
     ```powershell
     powershell -NoProfile -ExecutionPolicy Bypass -File "$HOME\.agents\skills\dual-agent-review\scripts\invoke-codex.ps1" -CheckOnly
     ```
   - macOS / Linux:
     ```bash
     bash "$HOME/.agents/skills/dual-agent-review/scripts/invoke-codex.sh" --check-only
     ```
2. If exit code is `0` (`CODEX_STATUS=READY`): run **Auto Mode** end-to-end without making the user copy-paste prompts.
3. If exit code is `11` (`CODEX_NOT_LOGGED_IN`) or `10` (`CODEX_NOT_FOUND`): inform the user concisely how to enable Auto Mode (run `codex login` in a terminal once), and immediately fall back to **Manual Mode** so the task continues uninterrupted.

### Routing Table

| Condition / User Intent | Action |
|---|---|
| `.dual-review/REVIEW.md` does not exist, or user asks to initialize / setup | Run **Step 0: Initialize**. If the user also described a task, immediately proceed to **Stage 1** (or **Stage 2** if user explicitly asks to skip planning). |
| User starts a new task (`新任务`) or swaps roles (`换角色` / `让 Codex 写你来审`) | Reset `.dual-review/PLAN.md`, `.dual-review/REVIEW.md`, and old `.dual-review/codex-*.md` (keep `AGENTS.md` and `.gitignore` intact), set the requested `Author` / `Reviewer`, and run **Stage 1**. |
| **Auto Mode** active and user gives a task (default: Antigravity Author, Codex Reviewer) | Run the full supervised loop automatically: **Stage 1A (Plan)** → **Auto Codex Plan Review (up to 2 rounds)** → **Stage 2 (Implement & Test)** → **Auto Codex Code Review + Fix (up to 2 rounds)** → present final audit summary for user commit (or pause early on `ESCALATED`). |
| **Auto Mode** active with swapped roles (Codex Author, Antigravity Reviewer) | Invoke Codex via `invoke-codex.ps1 -Sandbox workspace-write` for code Plan / Implement / Fix passes; Antigravity (Gemini) acts as strictly read-only Reviewer inspecting `PLAN.md` and `git diff`, writing `.dual-review/REVIEW.md`, and authoring all final narrative/prose deliverables and final user-facing summaries. |
| **Manual Mode** — user asks to review / 审查 / 挑毛病, OR `Next Actor: Reviewer` and user says "继续" | If `Stage: plan-review` → **Stage 1B: Plan Review**. If `Stage: code-review` → **Stage 3: Code Review**. |
| **Manual Mode** — user asks to implement / fix / 回应意见, OR `Next Actor: Author` and user says "继续" | If `Stage: plan-review` & `CHANGES_REQUESTED` → revise `PLAN.md` & reply in `REVIEW.md`. If `APPROVED` / `implement` → **Stage 2**. If `code-review` & `CHANGES_REQUESTED` → **Stage 4**. |
| `Stage: code-review` & `Status: APPROVED` | Confirm zero open `P0` blockers, summarize findings/fixes/pushbacks, and remind the user to inspect `git diff` and `git commit`. |

---

## Step 0: Initialize Project (`init`)

Read templates before creating files:
- [agents-protocol.md](./resources/agents-protocol.md)
- [plan-template.md](./resources/plan-template.md)
- [review-template.md](./resources/review-template.md)

1. **Inspect repository**: Detect tech stack, package manager, and real `build` / `test` / `lint` / `typecheck` commands (`package.json`, `pyproject.toml`, `Cargo.toml`, `go.mod`, `Makefile`, etc.). Never invent commands.
2. **Create or update `AGENTS.md`** at repo root:
   - Missing → create from `./resources/agents-protocol.md` with real detected commands.
   - Exists → keep existing content untouched; append only `## Dual-Agent Mutual Review Protocol` if absent.
3. **Create `.dual-review/PLAN.md` and `.dual-review/REVIEW.md`** from templates.
4. **Update `.gitignore`**: Ensure `.dual-review/` is ignored (append one line if missing; create `.gitignore` if absent).
5. **Check Git**: Run `git rev-parse --is-inside-work-tree`. If not a Git repo, warn the user that `git diff` requires Git and offer to run `git init`.
6. **Verify setup**: Confirm all 4 files exist and `git status --short` does not list `.dual-review/` as untracked.

---

## How to Invoke Codex in Auto Mode

Always pass the review prompt through a UTF-8 file (never inline complex multi-line strings in PowerShell arguments) and capture Codex's raw output to a round-numbered file:

1. Write the prompt to `.dual-review/codex-prompt.md` instructing Codex to:
   - Read `AGENTS.md`, `.dual-review/PLAN.md`, and `.dual-review/REVIEW.md`.
   - For **Plan Review**: verify every file/symbol/assumption against the real repository; do NOT edit files; output structured findings (`[PR-1]`, `[P0|P1|P2]`, Section, Issue, Suggestion) and an explicit verdict line: `VERDICT: APPROVED` (if 0 `P0`) or `VERDICT: CHANGES_REQUESTED`.
   - For **Code Review**: inspect `git status --short`, run the recorded `Diff Command` (default `git diff`), read all listed untracked files, optionally run read-only verification commands, and output structured findings (`[CR-1]`, `[P0|P1|P2]`, `file:line`, Failure Scenario, Suggested Fix) plus `VERDICT: APPROVED` or `VERDICT: CHANGES_REQUESTED`.
   - On **Round 2**: evaluate every `[FIXED]` item directly in the diff and objectively judge every `[PUSHBACK]`; do not add brand-new `P2` nits; output `VERDICT: APPROVED` if zero `P0` remain, else `VERDICT: DISPUTED` with exact remaining `P0` IDs.
   - Keep output to concise structured technical bullets/findings only (do NOT draft polished user-facing narrative prose; Gemini writes all final narrative text).
2. Run the helper script (give a generous notification timeout such as 180–300 seconds because thorough reviews take 1–3 minutes):
   - Windows (PowerShell):
     ```powershell
     powershell -NoProfile -ExecutionPolicy Bypass -File "$HOME\.agents\skills\dual-agent-review\scripts\invoke-codex.ps1" `
       -RepoDir "<absolute-repo-path>" `
       -PromptFile ".dual-review/codex-prompt.md" `
       -OutputFile ".dual-review/codex-plan-r1.md" `
       -Sandbox read-only
     ```
   - macOS / Linux:
     ```bash
     bash "$HOME/.agents/skills/dual-agent-review/scripts/invoke-codex.sh" \
       --repo-dir "<absolute-repo-path>" \
       --prompt-file ".dual-review/codex-prompt.md" \
       --output-file ".dual-review/codex-plan-r1.md" \
       --sandbox read-only
     ```
   *(Add `-SkipGitCheck` / `--skip-git-check` only if the workspace is not yet a Git repository. Add `-Model "<model>"` / `--model "<model>"` only if the user explicitly requested a specific Codex model.)*
3. Read the raw output file (e.g., `.dual-review/codex-plan-r1.md`) completely, record its findings verbatim into `.dual-review/REVIEW.md`, and proceed to the next step.

---

## Stage 1A: Author Plan (Author)

1. Explore relevant files in the codebase first (verify real paths, symbols, and patterns).
2. Fill `.dual-review/PLAN.md`: Goal, In/Out Scope, File Changes, Edge Cases & Risks, Verification Plan.
3. Update `.dual-review/REVIEW.md` header (`Stage: plan-review`, `Round: 1/2`, `Status: WAITING_FOR_REVIEW`, `Next Actor: Reviewer`).
4. In **Auto Mode**: immediately invoke Codex for **Plan Review** (`codex-plan-r1.md`). If `CHANGES_REQUESTED`, revise `.dual-review/PLAN.md` / write `[PUSHBACK]` in `.dual-review/REVIEW.md` and run Round 2 (`codex-plan-r2.md`). If still disputed after Round 2, set `Status: ESCALATED`, stop, and ask the user to decide before coding.
5. In **Manual Mode**: end turn with the Handoff Box.

## Stage 1B: Plan Review (Reviewer — Read-Only)

1. Read `.dual-review/PLAN.md` and verify assumptions against real project files. Do **NOT** edit source files or `.dual-review/PLAN.md`.
2. Check missing requirements, broken contracts, edge cases, security/concurrency risks, over-engineering, and test gaps.
3. Write numbered findings (`P0` / `P1` / `P2`) under `## Plan Review` in `.dual-review/REVIEW.md`.
4. Update header:
   - Zero open `P0` → `Status: APPROVED`, `Stage: implement`, `Next Actor: Author`.
   - Open `P0` & `Round < 2` → `Status: CHANGES_REQUESTED`, `Next Actor: Author`.
   - Open `P0` & `Round >= 2` → `Status: ESCALATED`, `Next Actor: User`, fill `## Escalated to User`.

---

## Stage 2: Implement & Verify (Author)

1. Implement strictly according to the approved `.dual-review/PLAN.md`. Log any necessary deviation in `.dual-review/REVIEW.md`.
2. Run project test, lint, and typecheck commands. Paste exact commands, exit codes, and concise output into `## Verification Evidence` in `.dual-review/REVIEW.md`.
3. Check `git status --short`. Leave changes uncommitted (`Diff Command: git diff`) or record `Diff Command: git diff <base>..HEAD`, and list all **untracked new files** in `.dual-review/REVIEW.md`.
4. Update `.dual-review/REVIEW.md` header (`Stage: code-review`, `Round: 1/2`, `Status: WAITING_FOR_REVIEW`, `Next Actor: Reviewer`).
5. In **Auto Mode**: immediately invoke Codex for **Code Review** (`codex-code-r1.md`). If `CHANGES_REQUESTED`, execute **Stage 4** and invoke Codex Round 2 (`codex-code-r2.md`).
6. In **Manual Mode**: end turn with the Handoff Box.

---

## Stage 3: Code Review (Reviewer — Strictly Read-Only)

1. **NEVER modify any project file** other than `.dual-review/REVIEW.md`.
2. Run `git status --short`, run the recorded `Diff Command`, and read every untracked new file plus surrounding context.
3. Optionally run read-only tests/typecheck/lint to confirm Author's evidence.
4. Log concrete findings (`ID`, `Severity`, `file:line`, `Issue / Failure Scenario`, `Suggested Fix`) under `## Code Review` in `.dual-review/REVIEW.md`.
5. On Round 2+: verify `[FIXED]` items in the actual diff and evaluate `[PUSHBACK]` objectively; close resolved items (`[RESOLVED]`). Do not add brand-new `P2` nits.
6. Update header:
   - Zero open `P0` → `Status: APPROVED`, `Next Actor: User`.
   - Open `P0` & `Round < 2` → `Status: CHANGES_REQUESTED`, `Next Actor: Author`.
   - Open `P0` & `Round >= 2` → `Status: ESCALATED`, `Next Actor: User`, fill `## Escalated to User`.

---

## Stage 4: Respond & Fix (Author)

1. Read every open finding in `.dual-review/REVIEW.md`.
2. Verify each finding against actual code before acting:
   - **Valid**: fix in code, re-run verification commands, mark `[FIXED]` with summary.
   - **Mistaken / out of scope**: do NOT blindly apply; mark `[PUSHBACK]` with concrete code evidence.
   - **Optional `P2` nit**: fix if trivial, otherwise mark `[DEFERRED]` with reason.
3. Refresh `## Verification Evidence` with new test output, set `Round: 2/2`, `Status: WAITING_FOR_REVIEW`, `Next Actor: Reviewer`, and update `Untracked Files`.

---

## Reporting & Handoff

- **In Auto Mode (when finished with `APPROVED` or paused at `ESCALATED`)**:
  **Gemini (Antigravity)** authors the final user-facing audit report and any final narrative/prose deliverables (README/docs/reports/changelogs), containing:
  1. Stage outcomes (`Plan Review`: rounds & verdict, `Code Review`: rounds & verdict).
  2. Summary of all Codex `P0` / `P1` findings, what was `[FIXED]`, and any `[PUSHBACK]` (plus links to `.dual-review/REVIEW.md` and raw `.dual-review/codex-*.md` files).
  3. Final verification command results.
  4. Next action for the user (`git diff` & `git commit`, or decision needed on `ESCALATED` items).

- **In Manual Mode**:
  Always conclude with a 2–4 bullet status summary plus a single copy-pasteable prompt block:
  - Handing off to Reviewer:
    ```text
    使用 dual-agent-review skill，作为 Reviewer 检查 .dual-review/REVIEW.md 并执行当前阶段审查（只读不改业务代码）。
    ```
  - Handing off to Author:
    ```text
    使用 dual-agent-review skill，作为 Author 读取 .dual-review/REVIEW.md，按当前阶段继续执行（处理审查意见时合理则修复并跑测试，不合理写明反驳理由）。
    ```
