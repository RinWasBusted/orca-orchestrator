# Harness Adapter: Generic (Claude Code / Codex / Cursor / OpenCode / CLI)

Load this adapter when `HARNESS_ADAPTER` is `generic` (or any non-Antigravity harness) in `~/.config/orchestration/config.json`.

## 1. Isolated Exploration
- If your harness provides a read-only subagent or explorer tool, delegate deep multi-file investigation to it and request a concise `file:line` invariant digest.
- If no subagent tool is available, inspect only targeted line ranges (`grep`/`rg` + bounded file slices) to keep the Coordinator context lean.

## 2. Worker Completion & Waiting (`WAKEUP_MODE`)
- **`reactive`:** End your turn immediately after launching workers and wait for the harness to deliver the completion event.
- **`poll`:** Periodically check status via `$ORCA_BIN orchestration check --run "$RUN_ID"` (or `worker-show --dispatch "<id>"`) using `POLL_INTERVAL_SEC` until all active dispatches settle.
- **`manual`:** Report the launched dispatch IDs to the user and wait for the user to resume once workers finish.

## 3. Multimodal / Screenshot Inspection
- If your active model and file-reading tool support image input, inspect captured `.png` artifacts directly.
- If running in a text-only harness, rely on DOM geometry assertions, accessibility/test assertions, and note `Visual inspection: text-only harness (manual review recommended)` in the handoff rather than failing silently.
