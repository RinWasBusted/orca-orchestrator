# Harness Adapters & Configuration Guide

`orca-orchestrator` separates **orchestration protocol semantics** from **host harness quirks**, allowing teams to adopt the same workflow regardless of whether their primary Coordinator runs in Antigravity, Claude Code, Codex CLI, Cursor, or OpenCode.

---

## 1. Host Harness Mapping

| Capability | Antigravity | Claude Code | Codex CLI | Cursor / OpenCode |
| :--- | :--- | :--- | :--- | :--- |
| **Skill Install Directory** | `~/.gemini/config/skills/` | `~/.claude/skills/` or `.claude/skills/` | `~/.codex/skills/` or `~/.agents/skills/` | `~/.agents/skills/` or `~/.cursor/skills/` |
| **Plugin Marketplace Support** | Via `install.sh` / `npx skills` | Native via `.claude-plugin/` | Via `install.sh` / `npx skills` | Via `install.sh` / `npx skills` |
| **Explore Subagent** | `invoke_subagent` (`research`) | `Agent` / `Task` (`Explore`) | `spawn_agent` | Targeted grep + `<= 80`-line slice reads |
| **Async Command Waiting** | Background task completion wakeup | Background Bash tool completion | Shell command execution | Native async notification (zero polling) |
| **Orca CLI Binary (`$ORCA_BIN`)** | `orca-ide` or `orca` shim | `orca` (auto-detected) | `orca` (auto-detected) | `orca` (or `ORCA_CLI_COMMAND`) |

Detailed worker-side capability rules live in [skills/orchestration/references/harness-compatibility.md](../skills/orchestration/references/harness-compatibility.md).

---

## 2. Configuration Precedence

`pipeline-helper.sh` loads role routing and environment toggles in strict precedence order (highest overrides lowest):

1. Explicit shell environment variables (`ORCA_WORKER_AGENT`, `ORCA_SDD_CODER_AGENT`, `ORCA_CLI_COMMAND`, etc.)
2. Explicit `$ORCA_ORCH_CONFIG` file path
3. Repository-local `<MAIN_ROOT>/.orca-orchestrator.env`
4. User global `${XDG_CONFIG_HOME:-$HOME/.config}/orca-orchestrator/profiles.env`
5. Built-in default [skills/orchestration/config/profiles.env](../skills/orchestration/config/profiles.env)

---

## 3. Switching Presets Without Editing Skill Files

Apply any bundled preset from [skills/orchestration/config/presets/](../skills/orchestration/config/presets) to your user config directory:

```bash
# Example: Switch to Claude reasoning + Codex implementation/testing
./scripts/install.sh --preset codex-claude

# Verify active resolution and installed worker binaries
./skills/orchestration/scripts/pipeline-helper.sh profiles
./skills/orchestration/scripts/pipeline-helper.sh doctor
```

### Linux `orca` vs. GNOME Screen Reader Protection

On Linux distributions with GNOME, `/usr/bin/orca` is often the GNOME accessibility screen reader rather than Orca IDE's CLI.
`pipeline-helper.sh` checks `ORCA_CLI_COMMAND` first, then `orca-ide`, and validates whether `orca` in `PATH` is the real Orca CLI or shim before falling back to `~/.config/orca/linux-orca-cli-shim/orca`.
On macOS and Windows, `orca` resolves directly.
