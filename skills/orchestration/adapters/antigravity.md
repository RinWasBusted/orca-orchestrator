# Harness Adapter: Antigravity

Load this adapter when `HARNESS_ADAPTER` is `antigravity` in `~/.config/orchestration/config.json`.
It maps generic orchestration primitives to Antigravity-specific tool behavior.

## 1. Isolated Exploration
- Use `invoke_subagent` with `TypeName: "research"` (`Explore`) to inspect deep function bodies, cross-file invariants, and test baselines without loading 200+ line source files into the Coordinator context.
- For quick 1 to 3 file lookups, use targeted `read_file` slices (`<= 80` lines) instead of spawning a subagent.

## 2. Reactive Wakeup (Zero Polling)
- When launching Orca workers or running long shell commands via `run_command` (`WaitMsBeforeAsync: 10000`), **end your turn immediately** when the command backgrounds or the worker launches.
- Wait for automatic Orca `worker_done` or background-task notifications instead of polling `manage_task(Action="status")` or `schedule`.

## 3. File Reading, Writing & Multimodal Images
- Inside child worktrees, always pass **absolute paths** (prefixed with `$PWD/`) to `read_file` to avoid relative-path permission errors.
- Keep individual `write_file` payloads reasonably sized (under ~600 lines; split large test suites into incremental `write_file` + `edit_file` calls) to avoid output stalls.
- Use `read_file` directly on `.png` screenshot paths for multimodal visual verification.
