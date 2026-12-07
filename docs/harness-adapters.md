# Harness Adapters & Configuration Guide

`orca-orchestrator` v4.0 separates **orchestration protocol semantics** from **host harness quirks** and **user model/quota preferences**, allowing any engineer to run the same workflow across Antigravity, Claude Code, Codex CLI, Cursor, or OpenCode.

---

## 1. Host Harness Adapters

Harness-specific tool ergonomics live outside core workflows in two lightweight adapters:
- [skills/orchestration/adapters/antigravity.md](../skills/orchestration/adapters/antigravity.md) - `invoke_subagent` (`research`), reactive zero-polling wakeup, absolute-path worktree reads, and multimodal PNG inspection.
- [skills/orchestration/adapters/generic.md](../skills/orchestration/adapters/generic.md) - Portable guidance for Claude Code, Codex CLI, Cursor, OpenCode, or CLI sessions supporting `reactive`, `poll`, and `manual` wakeup modes plus text-only fallbacks.

| Capability | Antigravity | Claude Code | Codex CLI | Cursor / OpenCode |
| :--- | :--- | :--- | :--- | :--- |
| **Skill Install Directory** | Global Antigravity skills dir | `~/.claude/skills/` or `.claude/skills/` | `~/.codex/skills/` or `~/.agents/skills/` | `~/.agents/skills/` or `~/.cursor/skills/` |
| **Plugin Marketplace Support** | Via `install.sh` / `npx skills` | Native via `.claude-plugin/` | Via `install.sh` / `npx skills` | Via `install.sh` / `npx skills` |
| **Harness Adapter** | `adapters/antigravity.md` | `adapters/generic.md` | `adapters/generic.md` | `adapters/generic.md` |
| **Wait Strategy (`wakeup_mode`)** | `reactive` | `reactive` or `poll` | `poll` or `manual` | `reactive` or `poll` |
| **Orca CLI Binary (`$ORCA_BIN`)** | `auto` (`orca-ide` / shim) | `auto` (`orca`) | `auto` (`orca`) | `auto` (`orca` or `ORCA_CLI_COMMAND`) |

---

## 2. Global JSON Configuration (`~/.config/orchestration/config.json`)

All machine-specific configuration lives in `${ORCHESTRATION_CONFIG:-${XDG_CONFIG_HOME:-$HOME/.config}/orchestration/config.json}`, validated against [config.schema.json](../skills/orchestration/schemas/config.schema.json).

Instead of hand-editing JSON, run the standalone **`/setup`** skill ([skills/setup/SKILL.md](../skills/setup/SKILL.md)) once on install (or whenever you switch models, quotas, or harnesses).

### Key Sections

- **`harness`:** `name`, `wakeup_mode` (`reactive | poll | manual`), `poll_interval_sec`, `adapter` (`antigravity | generic | <custom-path>`).
- **`runtime`:** `backend` (`orca`) and `cli_command` (`auto`, `orca-ide`, `orca`, or explicit path).
- **`pipeline`:** `root` (default `.pipeline` inside `MAIN_ROOT`, or an external absolute path like `~/.cache/orchestration/pipelines`).
- **`profiles` & `roles`:** Named `{ agent, args }` bundles mapped to logical roles (`worker`, `fast_worker`, `coder`, `sdd_coder`, `tester_red`, `tester`, `reviewer`) with ordered `fallback` arrays queried via `pipeline-helper.sh role-chain <role>`.
- **`workflow`:** `default_sdd_mode`, `max_fix_rounds`, `gates.gate1`, `gates.gate2`, `allow_coordinator_hotfix`, `strict_evidence`.
- **`git`:** `pr_provider` (`auto | github | gitlab | bitbucket | none`), `auto_commit`, `commit_style`.
- **`capabilities`:** Logical capability hooks (`setup`, `adr`, `ui_web`, `ui_mobile`, `ship`, `code_review`, `e2e_web`) supporting `"auto"`, upgrade-safe skill names (resolved dynamically across sibling dirs, `skill_search_roots`, and native plugin caches), explicit `SKILL.md` paths, or `null` to opt out.
- **`workflow_packs`, `policy_overlays`, `custom_roles`, `repo_overrides`:** Optional pluggable workflow directories (in addition to auto-discovered `~/.config/orchestration/workflows/`), global `.md` policy overlays, custom DAG roles, and per-repo overrides keyed by absolute path (zero files needed inside target repositories).

---

## 3. Linux `orca` vs. GNOME Screen Reader Protection

On Linux distributions with GNOME, `/usr/bin/orca` is often the GNOME accessibility screen reader rather than Orca IDE's CLI.
When `runtime.cli_command` is `auto`, `pipeline-helper.sh` checks `ORCA_CLI_COMMAND` first, then `orca-ide`, then verifies whether `orca` supports `orchestration --help` (skipping `/usr/bin/orca` on Linux) before checking `~/.config/orca/linux-orca-cli-shim/orca`.
On macOS, `orca` resolves directly.

Verify your active configuration and resolved binaries anytime with:

```bash
./skills/orchestration/scripts/pipeline-helper.sh doctor
```
