# AGENTS.md

Repository instructions for AI coding agents working inside `orca-orchestrator`.

## Repository Purpose

This repository packages a harness-portable Orca multi-agent orchestrator (`skills/orchestration/`) and optional companion skills (`skills/pr-review/`, `skills/rn-testing/`).

## Rules

- Preserve `skills/orchestration/config/profiles.env` default values unless explicitly asked to change defaults; put user or test overrides in presets, `~/.config/orca-orchestrator/profiles.env`, or `.orca-orchestrator.env`.
- Never hardcode user-specific home paths (such as `~/.gemini/config/skills/` or `/home/<user>`) inside skill playbooks or shell scripts; always resolve `SKILL_DIR` dynamically.
- Never hardcode a single vendor harness tool name (such as `invoke_subagent` or `manage_task`) as mandatory inside playbooks; describe the capability and map vendor tools in `skills/orchestration/references/harness-compatibility.md`.
- Run `npm run ci` (`node scripts/check-skills.mjs`, syntax checks, and `tests/test-pipeline-helper.sh`) after every change before committing.
- Never use em dashes; use a plain `-` instead.
