# Install Orca Orchestrator

This file is written so an AI coding agent (Antigravity, Claude Code, Codex CLI, Cursor, or OpenCode) or a human engineer can install and configure `orca-orchestrator` in under 3 minutes.

---

## Agent-Guided Setup

Work through these steps in order.
Skip any step whose check already passes.

### 1. Verify Prerequisites

Run:
```bash
git --version
orca --version 2>/dev/null || orca-ide --version 2>/dev/null
```
- `git` (2.15+ for worktrees) is required.
- Orca runtime CLI (`orca` or `orca-ide` on Linux) is required for launching supervised workers (`worker-start`).

### 2. Install the Skills

Choose one installation mode:

- **Option A: Installer script (Recommended - supports presets and symlinks):**
  ```bash
  git clone https://github.com/RinWasBusted/orca-orchestrator.git
  cd orca-orchestrator
  ./scripts/install.sh --target auto
  ```
  Pass `--symlink` if you want `git pull` updates to apply immediately across installed harnesses.
  Pass `--orchestration-only` to skip `pr-review` and `rn-testing`.

- **Option B: Universal Skills CLI (`npx skills`):**
  ```bash
  npx skills@latest add RinWasBusted/orca-orchestrator
  ```

- **Option C: Claude Code Plugin:**
  ```bash
  claude plugin marketplace add RinWasBusted/orca-orchestrator
  claude plugin install orca-orchestrator@rinwasbusted
  ```

### 3. Select Your Agent Profile Preset

Skip if you want the default Antigravity + Codex + Claude asymmetric profile (`skills/orchestration/config/profiles.env`).

Otherwise, ask the user which coding CLIs they have authenticated in Orca (`codex`, `claude`, `antigravity`, `cursor`, `opencode`), then install the matching preset to `~/.config/orca-orchestrator/profiles.env`:

```bash
# Examples:
./scripts/install.sh --preset codex-claude
# or:
./scripts/install.sh --preset claude-only
# or:
./scripts/install.sh --preset codex-only
# or:
./scripts/install.sh --preset cursor-mixed
```

For per-repository overrides without touching global settings, copy a preset into `<project-root>/.orca-orchestrator.env` (already ignored by `.gitignore` in typical setups, or add it to `.git/info/exclude`).

### 4. Run Doctor Diagnostics

Execute the helper's built-in diagnostics:

```bash
~/.agents/skills/orchestration/scripts/pipeline-helper.sh doctor
```

Confirm:
- `git` passes `[OK]`.
- `Orca CLI` resolves (`orca` or `orca-ide`).
- At least one configured worker agent from `ACTIVE_PROFILE_SOURCES` is available in Orca.

### 5. First Run

In any target project, invoke the `orchestration` skill with a multi-step engineering or audit task:
- Feature with tests & review (`SDD_ENGINEERING`)
- Parallel codebase/security audit (`PARALLEL_FANOUT`)
- Technical RFC / migration script (`PRODUCE_AND_VERIFY`)
- Multi-stage task dependency graph (`CUSTOM_DAG`)
