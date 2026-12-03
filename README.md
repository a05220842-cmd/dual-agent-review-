# dual-agent-review

An open **Agent Skill** for structured mutual supervision and cross-model code review between **Google Antigravity (Gemini)** and **OpenAI Codex (GPT)** inside the same Git repository.

一个面向 **Google Antigravity (Gemini)** 与 **OpenAI Codex (GPT)** 的跨模型互审 Agent Skill，让两个 AI 在同一个仓库中实现**方案互审、代码互审、技术反驳与闭环修复**，支持**零复制粘贴全自动模式（Auto Mode）**与手动模式（Manual Mode）。

---

## Why This Skill? / 核心特性

Single-model self-review often suffers from shared blind spots. `dual-agent-review` pairs two distinct model families under strict engineering guardrails:

- **Zero Copy-Paste Auto Mode（免复制全自动模式）**: Antigravity automatically invokes your local official OpenAI Codex CLI (`codex exec -s read-only`) via `scripts/invoke-codex.ps1` (Windows) or `scripts/invoke-codex.sh` (macOS/Linux).
- **Physical Read-Only Reviewer Sandbox（审校只读沙箱）**: Only the active Author may modify source files. During reviews, Codex runs inside `-s read-only`, guaranteeing it cannot accidentally modify business code.
- **Anti-Bias Raw Audit Trail（防篡改原始评审留痕）**: Codex's raw output is preserved verbatim under `.dual-review/codex-*.md` (gitignored) so you can always inspect its exact unfiltered feedback.
- **Verify, Don't Sycophantically Agree（允许合理反驳）**: Authors must independently verify each finding—marking valid fixes `[FIXED]` with fresh test evidence and mistaken/out-of-scope feedback `[PUSHBACK]` with concrete code evidence.
- **2-Round Deadlock Breaker（2 轮上限防死循环）**: Both Plan Review and Code Review are capped at 2 rounds. Remaining `P0` disagreements are automatically escalated to the user with both positions summarized side by side.
- **Gemini-Owned Final Narrative（最终叙述文本归 Gemini）**: Codex focuses on code, verification, and concise structured technical findings; all final user-facing narrative text (reports, summaries, README/docs prose, changelogs) is authored by Gemini (Antigravity).
- **Symmetric & Swappable（支持互换角色）**: Defaults to Antigravity as Author and Codex as Reviewer, and also supports swapping roles (Codex writes code in `workspace-write` sandbox while Antigravity reviews strictly read-only).

---

## Workflow / 协作流程

```text
User (1 sentence in Antigravity)
  │
  ├─► Step 0: Initialize AGENTS.md, .gitignore, .dual-review/{PLAN,REVIEW}.md
  ├─► Stage 1: Author writes PLAN.md ──► Codex read-only Plan Review (max 2 rounds)
  ├─► Stage 2: Author implements & runs real tests/lint
  ├─► Stage 3: Codex read-only Code Review on git diff & untracked files
  ├─► Stage 4: Author verifies ([FIXED] / [PUSHBACK]) & re-tests ──► Round 2 Verification
  └─► Final Audit Report by Gemini ──► User inspects git diff & commits
```

---

## Installation / 安装方式

Place this skill in the standard cross-agent global directory `~/.agents/skills/dual-agent-review` so **both Antigravity and OpenAI Codex** discover it automatically without duplicate entries.

### Windows (PowerShell)
```powershell
git clone https://github.com/a05220842-cmd/dual-agent-review-.git "$HOME\.agents\skills\dual-agent-review"
```

### macOS / Linux
```bash
git clone https://github.com/a05220842-cmd/dual-agent-review-.git "$HOME/.agents/skills/dual-agent-review"
chmod +x "$HOME/.agents/skills/dual-agent-review/scripts/invoke-codex.sh"
```

### Optional: Verify Local Codex CLI for Auto Mode
Make sure `@openai/codex` is installed (`npm install -g @openai/codex`) and either authenticated via `codex login`, `OPENAI_API_KEY`, or configured with a custom provider (`requires_openai_auth = false`) in `~/.codex/config.toml`:

```powershell
# Windows preflight check (zero tokens)
powershell -NoProfile -ExecutionPolicy Bypass -File "$HOME\.agents\skills\dual-agent-review\scripts\invoke-codex.ps1" -CheckOnly
```

```bash
# macOS / Linux preflight check (zero tokens)
bash "$HOME/.agents/skills/dual-agent-review/scripts/invoke-codex.sh" --check-only
```

*(If Codex CLI is unavailable, the skill seamlessly falls back to **Manual Mode** with 1-line copy-paste handoff prompts.)*

---

## Usage / 使用方式

Start a fresh conversation in any project and invoke the skill with a single sentence:

- **Start a new mutually reviewed task (Auto Mode)**:
  ```text
  用 dual-agent-review 实现 <你的需求>
  ```
- **Initialize a repository only**:
  ```text
  用 dual-agent-review 初始化这个项目
  ```
- **Swap roles (Codex implements, Antigravity reviews)**:
  ```text
  用 dual-agent-review 换角色（Codex 为 Author，Antigravity 为 Reviewer），实现 <你的需求>
  ```
- **Force Manual Mode** (if you prefer pasting between windows yourself):
  ```text
  用 dual-agent-review 手动模式开始做 <你的需求>
  ```

---

## Repository Layout / 目录结构

```text
dual-agent-review/
├── SKILL.md                      # Main Agent Skill instructions & auto-dispatch router
├── README.md                     # Documentation
├── LICENSE                       # MIT License
├── resources/
│   ├── agents-protocol.md        # Shared AGENTS.md protocol template
│   ├── plan-template.md          # .dual-review/PLAN.md template
│   └── review-template.md        # .dual-review/REVIEW.md ledger template
└── scripts/
    ├── invoke-codex.ps1          # Headless Codex CLI runner for Windows (UTF-8, read-only default)
    └── invoke-codex.sh           # Headless Codex CLI runner for macOS / Linux
```

---

## License

MIT
