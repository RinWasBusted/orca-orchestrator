---
name: setup
description: >-
  Standalone environment analyzer, onboarding wizard, and doctor for the modular orchestration skill framework.
  Probes the user's machine (OS, harness, runtime CLI, installed AI CLIs, PR tools, and sibling skills) without reading secrets,
  recommends a tailored configuration, writes ~/.config/orchestration/config.json, and verifies health.
  Use on first install, when switching models/quotas/harnesses, or when debugging environment issues.
---

# Framework Setup & Doctor Skill

Use this skill to **initialize**, **reconfigure**, or **diagnose** `~/.config/orchestration/config.json` (or `$ORCHESTRATION_CONFIG` / `$XDG_CONFIG_HOME/orchestration/config.json`).
Never store user configuration inside a skill installation folder so skill updates never overwrite personal settings.

---

## 1. Secret-Safety Boundary (Mandatory)

During system probing, **NEVER** read `.env`, API keys, auth tokens, `~/.netrc`, `~/.ssh`, or credential files.
Only check:
- OS and available binaries via `command -v` / `--version` / `--help`
- Installed skill directory listings (`SKILL.md` paths)
- Existing `~/.config/orchestration/config.json` (if present)

---

## 2. Step-by-Step Setup / Reconfigure Flow

### Step 1: Probe the User's Machine (Read-Only)
Run a single read-only probe command to discover what exists on this machine:

```bash
echo "OS=$(uname -s)"
for bin in orca-ide orca antigravity codex claude gemini opencode aider gh glab node python3; do
  p="$(command -v "$bin" 2>/dev/null || true)"
  echo "BIN:${bin}=${p:-MISSING}"
done
for root in \
  "$HOME/.gemini/config/skills" "$HOME/.agents/skills" "$HOME/.claude/skills" "$HOME/.codex/skills" "$HOME/.cursor/skills" "$HOME/.config/opencode/skills" \
  "$HOME/.gemini/config/plugins" "$HOME/.claude/plugins/cache" "$HOME/.codex/plugins" "$HOME/.agents/plugins" "$HOME/.cursor/plugins"; do
  if [[ -d "$root" ]]; then
    find "$root" -maxdepth 6 -name "SKILL.md" 2>/dev/null | sed "s|^|SKILL:|"
  fi
done
```

Once `orchestration/scripts/pipeline-helper.sh` is located (either relative to sibling skills or from the `SKILL:` output above), prefer running `"$HELPER" discover` to inspect resolved capabilities across sibling dirs, flat skill roots, and native plugin caches, plus any installed workflow packs.

Also check:
- **Linux `orca` safety:** If `OS=Linux` and `orca` resolves to `/usr/bin/orca`, treat it as the GNOME screen reader and prefer `orca-ide` (or the user's Orca CLI shim).
- **Current Coordinator harness:** Identify which harness is running this session (`antigravity`, `claude-code`, `codex`, `cursor`, `opencode`, or `generic`) to recommend `wakeup_mode` (`reactive` for harnesses with push notifications, `poll` or `manual` otherwise) and `adapter` (`antigravity` vs `generic`).
- **Existing config:** If `~/.config/orchestration/config.json` already exists, read it so reconfiguration preserves any user-defined `custom_roles`, `policy_overlays`, or `repo_overrides`.

### Step 2: Recommend & Confirm With the User
Present a brief summary of what was detected (OS, runtime CLI, installed agent CLIs, discovered sibling skills) and ask **only** what cannot be detected reliably from the machine:

1. **Active Subscriptions, Role Profiles & Quota Fallback:**
   - Having a CLI installed does not guarantee active quota.
   - Propose a concrete `profiles` + `roles` mapping using **only** the CLIs detected on the machine (for example, if only `claude` is installed, map all roles to `claude` with empty fallback; if multiple CLIs are installed, propose primary + fallback order) and ask the user to confirm or specify custom `--model` / `--effort` flags.
   - Optionally configure `roles.orchestrator` (used by `meta-orchestration` for Phase Orchestrators; inherits `reviewer -> worker` when omitted) and `workflow.autonomy_prefix` (for example, `/goal` on harnesses supporting autonomous goal directives).
2. **Autonomy & Budget Preset:**
   - **Strict SDD (Recommended for production repos):** `default_sdd_mode: FULL_SDD`, `max_fix_rounds: 2`, Gate 1 & Gate 2 `require_approval`, `allow_coordinator_hotfix: false`.
   - **Balanced:** `default_sdd_mode: FAST_DELIVERY`, `max_fix_rounds: 2`, Gate 1 `auto_if_no_open_questions`, Gate 2 `require_approval`.
   - **Fast / Low-Cost:** `default_sdd_mode: BUILD_AND_VERIFY`, `max_fix_rounds: 1`, `allow_coordinator_hotfix: true`.
3. **Pipeline Storage Preference:**
   - Inside each repo (`.pipeline`, automatically added to local `.git/info/exclude`) - **default**.
   - External user cache (`~/.cache/orchestration/pipelines`, keeps repos untouched).

### Step 3: Write `~/.config/orchestration/config.json`
1. Locate the `orchestration` skill directory (from `"$HELPER" discover` or the `SKILL:` paths above) to link `$schema` to `<orchestration-dir>/schemas/config.schema.json`.
2. Populate `capabilities` cleanly:
   - Prefer upgrade-safe skill names (such as `"adr"`, `"ui-verify"`, `"rn-testing"`, `"ship"`, `"pr-review"`) or `"auto"` when skills live inside versioned native plugin caches so plugin upgrades never break saved paths.
   - Use an explicit `SKILL.md` path only when pinning a custom skill outside standard search/plugin roots, and set `null` (or `"disabled"`) to explicitly opt out of a capability.
   - Standard capability keys: `setup`, `adr`, `ui_web`, `ui_mobile`, `ship`, `code_review`, `e2e_web`.
3. Preserve any existing `workflow_packs`, `custom_roles`, `policy_overlays`, and `repo_overrides` when reconfiguring.
4. Write valid formatted JSON to `~/.config/orchestration/config.json` (creating `~/.config/orchestration/` if needed).

### Step 4: Verify With `doctor`
Run the helper's built-in health check:
```bash
"<orchestration-dir>/scripts/pipeline-helper.sh" doctor
```
Resolve any `[FAIL]` or unexpected `[WARN]` items, then summarize the active config path, role routing, and enabled capabilities for the user.

---

## 3. Doctor-Only Mode

If the user asks to check, troubleshoot, or audit their setup without reconfiguring:
1. Run `"<orchestration-dir>/scripts/pipeline-helper.sh" doctor`.
2. Report broken capability paths, missing agent binaries, invalid JSON, or runtime CLI issues, and offer targeted fixes.
