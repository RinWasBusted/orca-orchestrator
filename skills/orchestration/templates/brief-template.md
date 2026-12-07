# Orchestration Brief: <Short Task Title>

- **TASK_SLUG:** `<task-slug>`
- **SHARED_PIPELINE_PATH:** `<absolute-pipeline-dir>`
- **WORKFLOW_MODE:** `PARALLEL_FANOUT | PRODUCE_AND_VERIFY | CUSTOM_DAG`
- **WORKSPACE_MODE:** `current | new-child` <!-- Use 'current' only for read-only shards or strictly disjoint WRITE_SCOPE; use 'new-child' for overlapping code edits -->
- **GIT_COMMIT_REQUIRED:** `false | true`
- **REQUIRED_SKILLS:** `<comma-separated resolved capability skill paths | NONE>`
- **VERIFICATION_COMMANDS:** `NONE | <custom scoped check command returning countable output>`

---

## 1. OPEN QUESTIONS & BLOCKING GATES
<!-- Halt before dispatching workers if any item remains unchecked (- [ ]). If none, write: NONE - Ready for Dispatch -->
- [ ] Question 1: <Scope ambiguity, missing input, or approval gate>

---

## 2. Objective & Context
- **Goal:** <1-3 sentences describing the concrete outcome requested by the user.>
- **Inputs & Reference Paths:** `<files, directories, URLs, or datasets to inspect>`

---

## 3. Task / Shard Decomposition & File-Ownership (`WRITE_SCOPE`)
<!-- Every worker must have an explicit OUTPUT_PATH and non-overlapping WRITE_SCOPE when sharing a workspace. -->

| Task / Shard ID | Role | Skills (`--skill`) | Workspace (`current` / `new-child`) | Allowed `WRITE_SCOPE` | `OUTPUT_PATH` | Dependencies |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| `<shard-1>` | `executor` | `NONE` | `current` | `READ_ONLY_PROJECT` | `<pipeline-dir>/outputs/shard-1.md` | `NONE` |
| `<critic-1>` | `critic` | `code_review \| NONE` | `current` | `READ_ONLY_PROJECT` | `<pipeline-dir>/review.md` | `shard-1` |

---

## 4. Verifiable Exit Criteria (Non-Empty Evidence Required)
- **Criterion 1:** <Concrete condition Critic can independently spot-check.>
- **Criterion 2:** <Every output must contain countable evidence: inspected file counts, citations, or check outputs.>

---

## 5. Non-Goals & Constraints
- **Out of Scope:** <Files, directories, or actions workers must NOT touch.>
- **Safety / Format Constraints:** <Confidentiality, read-only rules, or required output schema.>
