# AGENTS.md

Repository instructions for AI coding agents working inside `orca-orchestrator`.

## Repository Purpose

This repository packages a modular, config-driven multi-agent and multi-harness workflow and coordination framework (`skills/orchestration/`) alongside standalone sibling skills (`skills/setup/`, `skills/adr/`, `skills/ui-verify/`, `skills/ship/`, `skills/pr-review/`, `skills/rn-testing/`).
Today it uses **Orca** (`runtime.backend: "orca"`) as its default coordinator runtime; making the coordinator tool flexible and pluggable is a later goal defined in [VISION.md](./VISION.md).

## Rules

- Keep user machine configuration (agents, model IDs, quota fallback chains, capability paths, workflow gates) inside `~/.config/orchestration/config.json` (schema: `skills/orchestration/schemas/config.schema.json`), never hardcoded inside skill playbooks.
- Never hardcode user-specific home paths (such as `~/.gemini/config/skills/` or personal home directories) inside skill prose or shell scripts; always resolve `SKILL_DIR` dynamically.
- Never hardcode a single vendor harness tool name (such as `invoke_subagent` or `manage_task`) inside core playbooks; isolate harness-specific ergonomics inside `skills/orchestration/adapters/`.
- Keep new role contracts, report templates, and standalone domain skills independent of coordinator-specific CLI verbs or storage assumptions where possible so flexible coordinator backends can plug in later ([VISION.md](./VISION.md)).
- Run `npm run ci` (`node scripts/check-skills.mjs`, syntax checks, and `tests/test-pipeline-helper.sh`) after every change before committing.
- Never use em dashes; use a plain `-` instead.
