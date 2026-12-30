# Install `orca-orchestrator`

This file is written so an AI coding agent (Antigravity, Claude Code, Codex CLI, Cursor, or OpenCode) or a human engineer can install and configure `orca-orchestrator` - a multi-agent, multi-harness workflow and coordination framework currently powered by the Orca runtime ([VISION.md](./VISION.md)) - in under 3 minutes.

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
- `git` (2.15+ for worktrees) and `node` or `python3` (for JSON config parsing) are required.
- Orca runtime CLI (`orca` or `orca-ide` on Linux) is currently required as the default coordinator backend for launching supervised workers (`worker-start`).

### 2. Install the Skills

Choose one installation mode:

- **Option A: Installer script (Recommended - supports symlinks and multi-harness targeting):**
  ```bash
  git clone https://github.com/RinWasBusted/orca-orchestrator.git
  cd orca-orchestrator
  ./scripts/install.sh --target auto
  ```
  Pass `--symlink` if you want `git pull` updates to apply immediately across installed harnesses.
  Pass `--packs core` (or `--packs core,engineering` / `--packs core,ui`, defined in [catalog.json](./catalog.json)) to install only the skill packs you need without colliding with existing skills.
  Pass `--orchestration-only` to install only `orchestration` without `setup` or sibling packs.

- **Option B: Universal Skills CLI (`npx skills`):**
  ```bash
  npx skills@latest add RinWasBusted/orca-orchestrator
  ```

- **Option C: Claude Code Plugin:**
  ```bash
  claude plugin marketplace add RinWasBusted/orca-orchestrator
  claude plugin install orca-orchestrator@rinwasbusted
  ```

### 3. Generate Your Global Config (`/setup`)

Invoke the standalone **`setup`** skill ([skills/setup/SKILL.md](./skills/setup/SKILL.md)) inside your AI harness.
It will:
1. Run a secret-safe system probe (OS, Orca CLI binary, installed AI worker CLIs, PR CLIs, and installed skills across standard skill directories).
2. Recommend role profiles, quota fallback order, and an autonomy preset for your confirmation.
3. Write `~/.config/orchestration/config.json` (validated against [config.schema.json](./skills/orchestration/schemas/config.schema.json)) outside the skill folder so future skill updates never overwrite your settings.

### 4. Run Doctor Diagnostics

Execute the helper's built-in diagnostics:

```bash
./skills/orchestration/scripts/pipeline-helper.sh doctor
```

Confirm:
- `git` passes `[OK]`.
- `~/.config/orchestration/config.json` parses cleanly.
- Runtime CLI (`orca` or `orca-ide`) and your configured worker agent CLIs resolve on `PATH`.
- Installed capability skills (`setup`, `adr`, `ui_web`, `ui_mobile`, `ship`, `code_review`) resolve cleanly.

### 5. First Run

In any target project, invoke the `orchestration` skill with a multi-step engineering or audit task:
- Feature with tests & review (`SDD_ENGINEERING`)
- Parallel codebase/security audit (`PARALLEL_FANOUT`)
- Technical RFC / migration script (`PRODUCE_AND_VERIFY`)
- Multi-stage task dependency graph (`CUSTOM_DAG`)

For large multi-domain epics spanning 3+ sequential phases, invoke `meta-orchestration` to dispatch autonomous Phase Orchestrators across isolated child worktrees.
