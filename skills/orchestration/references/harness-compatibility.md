# Harness Compatibility & Capability Mapping

The Orca Multi-Agent Orchestrator protocol is written around **capabilities** rather than a single vendor IDE or agent CLI.
Use this reference when running the Coordinator or dispatched workers under **Antigravity**, **Claude Code**, **Codex CLI**, **Cursor**, or **OpenCode**.

---

## 1. Capability Mapping Across Coordinator Harnesses

| Protocol Capability | Antigravity | Claude Code | Codex CLI | Cursor / OpenCode |
| :--- | :--- | :--- | :--- | :--- |
| **Read-only Exploration Subagent** | `invoke_subagent` (`research`) | `Agent` / `Task` (`Explore`) | `spawn_agent` (read-only) | Scoped grep + `<= 80`-line slice reads if subagents are unavailable |
| **File & Slice Reading** | `read_file` (`StartLine` / `EndLine`, absolute paths) | `Read` (`offset` / `limit`) | Shell `sed`/`nl` or file read tool | Native file reader (`offset`/`limit`) |
| **Targeted Code Search** | `grep_search` / `run_command` (`rg`) | `Grep` / `Glob` | `rg` / `find` via shell | Workspace search / `rg` |
| **Multimodal Screenshot Audit** | `read_file` / `view_image` on `.png` | `Read` on `.png` | `view_image` / vision input | Native image viewer or DOM assertion fallback if headless text-only |
| **Background Command Wakeup** | `run_command` (`WaitMsBeforeAsync: 10000`), end turn instead of `manage_task` / `schedule` | Bash tool `run_in_background`, wait for completion notification | Shell command wait/notification | Native async tool completion (never poll in a loop) |
| **Skill Discovery Path** | `~/.gemini/config/skills/` | `~/.claude/skills/` or `.claude/skills/` | `~/.codex/skills/` or `.agents/skills/` | `~/.agents/skills/` or `.agents/skills/` |
| **Orca CLI Command (`$ORCA_BIN`)** | `orca-ide` (Linux AppImage) or `orca` shim | `orca` (or `orca-ide` on Linux without shim) | `orca` (or `orca-ide` on Linux without shim) | `orca` (or `ORCA_CLI_COMMAND` override) |

---

## 2. Customizing Agent Routing & Fallback Chains Without Editing Prompts

Role routing lives in `skills/orchestration/config/profiles.env` and is loaded by `pipeline-helper.sh` in this order (lowest to highest priority):

1. `<skill-dir>/config/profiles.env` (default Antigravity + Codex + Claude asymmetric setup)
2. `${XDG_CONFIG_HOME:-$HOME/.config}/orca-orchestrator/profiles.env` (user global override or preset)
3. `<MAIN_ROOT>/.orca-orchestrator.env` (repository-specific override)
4. `$ORCA_ORCH_CONFIG` file and explicit `ORCA_*` environment variables

### Bundled Presets (`config/presets/`)

| Preset File | Coordinator / Critic | SDD Coder | Tester | Reviewer | Best For |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `antigravity-codex-claude.env` *(Default)* | `antigravity` (`gemini-4-hydrogen`) | `codex` | `codex` | `codex` | Asymmetric multi-vendor setup using Antigravity, Codex, and Claude |
| `codex-claude.env` | `claude` | `codex` | `codex` | `claude` | Non-Antigravity users pairing Claude reasoning with Codex execution |
| `claude-only.env` | `claude` | `claude` | `claude` | `claude` | Teams standardized purely on Claude Code |
| `codex-only.env` | `codex` | `codex` | `codex` | `codex` | Teams standardized purely on Codex CLI |
| `cursor-mixed.env` | `claude` | `cursor` | `codex` | `claude` | Cursor + Codex + Claude mixed environments |

### Fallback Chain Format

Each `*_FALLBACK_CHAIN` variable uses `|`-separated `<agent>:<model_args>` pairs:

```bash
TESTER_RED_FALLBACK_CHAIN="codex:|antigravity:--model gemini-4-neon --effort high|claude:"
```

When tier 1 fails with quota/rate-limit exhaustion (`429`, `quota`, `usage limit`, `insufficient_quota`) before writing its handoff file, the Coordinator stops/releases the failed dispatch without incrementing `fix_round`, preserves the worktree, and launches the next `<agent>` and `<model_args>` entry in the chain.

---

## 3. Environment Overrides Reference

- `ORCA_CLI_COMMAND`: Force exact Orca binary (e.g., `orca`, `orca-ide`, or full shim path).
- `ORCA_ORCH_SKILL_DIR`: Force exact orchestration skill directory path.
- `ORCA_ORCH_CONFIG`: Path to an extra `.env` override file.
- `ORCA_ADR_DIR`: Override ADR directory (default `docs/adr`).
- `ORCA_ORCH_BOOTSTRAP_DEPS=0`: Skip copying `node_modules` and `.venv`/`venv` into child worktrees (useful for huge monorepos with custom workspace stores).
- `ORCA_ORCH_BOOTSTRAP_ENV=0`: Skip copying untracked `.env*` files into child worktrees.
