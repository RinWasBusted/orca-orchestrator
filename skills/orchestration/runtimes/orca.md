# Coordinator Runtime Adapter: Orca (`backend: orca`)

Load this runtime adapter when `RUNTIME_BACKEND` is `orca` (or `RUNTIME_ADAPTER_FILE` resolves here).
It maps runtime-neutral orchestration primitives (creating runs/tasks, starting workers, messaging, gates, and releasing workers) onto `$ORCA_BIN orchestration ...`.

---

## 1. Binary Resolution & Linux Screen-Reader Safety

- `pipeline-helper.sh config-env` exports `RUNTIME_BIN` and `ORCA_BIN` (honoring `ORCA_CLI_COMMAND`, `runtime.cli_command`, `orca-ide`, `orca` verified with `orchestration --help`, and `~/.config/orca/linux-orca-cli-shim/orca` on Linux so `/usr/bin/orca` GNOME screen reader is never invoked accidentally).

---

## 2. Canonical Orca Runtime Commands

### Create a Run & Task Graph
```bash
$ORCA_BIN orchestration run-create --objective "<concise goal>" --json
```
When orchestrating a DAG with explicit dependencies:
```bash
$ORCA_BIN orchestration task-create \
  --run "$RUN_ID" \
  --task-title "[<stage-id>] <Title> [Pipeline: ${PIPELINE_DIR}] [Helper: ${HELPER}]" \
  --spec-file "$SPEC_FILE" \
  --deps '["<upstream_task_id>"]' \
  --json
```

### Start a Stage Worker
Resolve role credentials first with `eval "$("$HELPER" resolve-role <role-key>)"`, then launch:
```bash
$ORCA_BIN orchestration worker-start \
  --task-title "<Task Title> [Pipeline: ${PIPELINE_DIR}] [Helper: ${HELPER}]" \
  --spec-file "$SPEC_FILE" \
  --worktree <current | new-child --base-branch <BASE_BRANCH> --name "<branch>"> \
  --agent "$AGENT" $MODEL_ARGS --json
```
Optionally pass `--task <task_id>` when binding to a registered task node.

### Check Status, Steer, Escalate & Human Gates
- Check active run status (never pass `--from` to `check`):
  ```bash
  $ORCA_BIN orchestration check --run "$RUN_ID"
  ```
- Inspect worker status or read output logs:
  ```bash
  $ORCA_BIN orchestration worker-show --dispatch "<dispatch_id>"
  $ORCA_BIN orchestration worker-read --dispatch "<dispatch_id>" --source auto
  ```
- Send fix-round / revision instructions or broadcast:
  ```bash
  $ORCA_BIN orchestration send --to "dispatch:<dispatch_id>" --subject "<subject>" --body "<message>"
  ```
- Create or resolve a human gate inside a task graph:
  ```bash
  $ORCA_BIN orchestration gate-create --task "<task_id>" --question "<question>"
  ```
- Worker-to-Coordinator escalation (only when running under Orca):
  ```bash
  "$ORCA_BIN" orchestration ask ...
  ```

### Release Settled Workers
Release workers only after final verification or Gate 2 sign-off so dispatches remain reachable during post-review fixes:
```bash
$ORCA_BIN orchestration worker-release --dispatch "<dispatch_id>"
```
