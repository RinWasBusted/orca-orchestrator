# Creating Custom Workflows

Making **workflows** and **agent coordination** easy to create across harnesses is a primary goal of `orca-orchestrator` (see [VISION.md](../VISION.md)).
The framework discovers user-defined workflows automatically without editing [skills/orchestration/SKILL.md](../skills/orchestration/SKILL.md).
Any workflow you add plugs straight into the same Coordinator router, `render-spec` compiler, `role-chain` quota fallback, worktree hydration, and `verify-handoff` gates used by the built-in workflows.

> [!NOTE]
> Today, stage dispatch runs through `${RUNTIME_ADAPTER_FILE}` ([runtimes/orca.md](../skills/orchestration/runtimes/orca.md)), which maps worker launches onto `$ORCA_BIN orchestration ...` as the current default coordinator runtime.
> Keep your workflow contracts, roles, skills, and report templates focused on **coordination semantics** so they stay portable as flexible coordinator backends are added later.

---

## 1. Where to Put a Custom Workflow

Choose one of three locations:

1. **Zero-Config User Drop-In (Single Machine):**
   - Save your workflow Markdown file at `~/.config/orchestration/workflows/<my-workflow>.md`.
   - It is auto-discovered immediately with zero changes to `config.json`.
2. **Project-Local Drop-In (Per Git Repository):**
   - Save your workflow inside `<repo>/.orchestration/workflows/<my-workflow>.md` (plus optional `.orchestration/roles/` and `.orchestration/templates/`).
   - Anyone running inside that repository discovers it automatically.
3. **Shareable Workflow Pack (Team or External Pack Repo):**
   - Create a folder containing a `workflows/` subdirectory (for example, `~/my-workflows/workflows/<my-workflow>.md`) and optionally sibling `roles/` and `templates/` directories (`render-spec --role` and `--template` resolve assets directly from registered packs, `~/.config/orchestration/`, and `<repo>/.orchestration/`).
   - Register the pack root in `~/.config/orchestration/config.json`:
     ```json
     {
       "workflow_packs": ["~/my-workflows"]
     }
     ```

Verify discovery anytime:

```bash
./skills/orchestration/scripts/pipeline-helper.sh list-workflows
./skills/orchestration/scripts/pipeline-helper.sh doctor
```

---

## 2. Required YAML Frontmatter

Every workflow file must begin with a 3-field YAML frontmatter block so `list-workflows` and the Coordinator router can index it:

```yaml
---
mode: MY_WORKFLOW_MODE
workspace_default: current
summary: One-line description of when the Coordinator should choose this workflow
---
```

- **`mode`:** Unique `UPPER_SNAKE_CASE` identifier (do not collide with `SDD_ENGINEERING`, `PARALLEL_FANOUT`, `PRODUCE_AND_VERIFY`, or `CUSTOM_DAG`).
- **`workspace_default`:** `current` (read-only analysis or strictly disjoint `WRITE_SCOPE`) or `new-child` (isolated Git worktree per writer).
- **`summary`:** Concrete trigger criteria so the Coordinator knows when to route a user request to this playbook.

Start from the bundled skeleton at [skills/orchestration/templates/workflow-template.md](../skills/orchestration/templates/workflow-template.md).

---

## 3. The 4 Building Blocks of Any Workflow

A workflow file is pure **Coordinator wiring**: it defines stages and maps each stage to a **Profile**, **Role**, **Skills**, **Report Template**, and **Verification Gate**.

### 3.1 Role Profiles & Quota Fallback (`config.json`)
- Reuse built-in role keys (`worker`, `fast_worker`, `coder`, `sdd_coder`, `tester_red`, `tester`, `reviewer`) or define custom entries under `custom_roles` in `~/.config/orchestration/config.json`:
  ```json
  {
    "custom_roles": {
      "security_auditor": {
        "prompt": "~/my-workflows/roles/security-auditor.md",
        "profile": "claude_opus",
        "fallback": ["codex_high"]
      }
    }
  }
  ```
- Resolve `AGENT` and `MODEL_ARGS` cleanly via `eval "$("$HELPER" resolve-role <role-key> [--tier <n>])"`, or inspect all tiers via `"$HELPER" role-chain <role-key>`, so quota/rate-limit fallback works automatically.

### 3.2 Worker Role Contracts (`--role`)
- Reuse any thin built-in role inside `skills/orchestration/roles/`:
  - `executor` - general shard/task worker obeying `WRITE_SCOPE` and `GIT_COMMIT_REQUIRED`
  - `critic` - read-only spot-checking verifier and synthesizer
  - `coder` - reuse-first software implementer in a Git worktree
  - `tester` - Blind Red TDD and independent verification QA engineer
  - `reviewer` - read-only 4-pillar SDD diff auditor
- Or pass a `custom_roles` key name, a role name from `workflow_packs` / `~/.config/orchestration/roles/` / `<repo>/.orchestration/roles/`, or an explicit `/path/to/custom-role.md` file to `render-spec --role`.

### 3.3 Explicit Per-Stage Skills (`--skill`)
- The workflow file owns **which stage receives which skills** via repeatable or comma-separated `--skill` flags on `render-spec`:
  - **Portable capability slots** (recommended for shared/public workflows): `code_review`, `ui_web`, `ui_mobile`, `e2e_web`, `adr`, `ship`.
    Each user maps these to their preferred skill in `config.json`.
  - **Concrete skill names** (great for personal or stack-specific workflows): pass the installed skill directory name (for example, `security-review`, `pr-review`, `optimizing-ef-core-queries`) or an explicit `SKILL.md` path.
- Missing optional skills degrade gracefully (`[OPTIONAL - NOT INSTALLED]`) without crashing the dispatch.

### 3.4 Report Templates & `verify-handoff` Gates (`--template`)
- Reuse any of the 6 canonical report templates in `skills/orchestration/templates/`:
  - `output` -> `outputs/<id>.md` (`status: DONE | BLOCKED | FAILED`), verified with `"$HELPER" verify-handoff <slug> output "outputs/<id>.md"`
  - `critic-review` -> `review.md` (`verdict: APPROVED | NEEDS_REVISION | REJECTED`), verified with `"$HELPER" verify-handoff <slug> output "review.md"`
  - `red-test-baseline` -> `red-test-baseline.md`, verified with `verify-handoff <slug> red`
  - `changes` -> `changes.md`, verified with `verify-handoff <slug> coder`
  - `test-results` -> `test-results.md`, verified with `verify-handoff <slug> tester-p2`
  - `review` -> `review.md`, verified with `verify-handoff <slug> reviewer`
- You can also pass a template name from `workflow_packs` / `~/.config/orchestration/templates/` / `<repo>/.orchestration/templates/` or an explicit `--template /path/to/my-template.md`.
  Keep YAML frontmatter starting with `status: DONE | BLOCKED | FAILED` or `verdict: APPROVED | NEEDS_REVISION | REJECTED` so `"$HELPER" verify-handoff <slug> output <file>` validates it out of the box (including Anti-Empty-Pass evidence checks).

---

## 4. Complete Worked Example: Multi-Model `ARENA_BAKEOFF`

Save the file below as `~/.config/orchestration/workflows/arena-bakeoff.md` to add a `pstack`-style multi-model competing design/code bakeoff workflow on top of `orca-orchestrator`:

```markdown
---
mode: ARENA_BAKEOFF
workspace_default: new-child
summary: Competing multi-model candidates in isolated worktrees, scored by a cross-family Critic judge, then picked and grafted
---

# Workflow: Multi-Model Arena Bakeoff

Use this workflow when `WORKFLOW_MODE` is **`ARENA_BAKEOFF`** (high-ambiguity architectures or contested designs where competing candidate approaches should be compared before committing).

## 1. Stage Wiring

| Stage (`stage-id`) | Config Role | `--role` / `--template` | `--skill` | `--output` | `--worktree` |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `candidate-a` | `sdd_coder` | `executor` / `output` | `adr` *(if architectural)* | `outputs/candidate-a.md` | `new-child --base-branch <BASE_BRANCH> --name "arena/<slug>-a"` |
| `candidate-b` | `worker` *(distinct model family)* | `executor` / `output` | `adr` *(if architectural)* | `outputs/candidate-b.md` | `new-child --base-branch <BASE_BRANCH> --name "arena/<slug>-b"` |
| `judge` | `reviewer` *(cross-family)* | `critic` / `critic-review` | `code_review` | `review.md` | `current` |

## 2. Step-by-Step Lifecycle

### Step 1: Frame Contract & Rubric
1. Run `eval "$("$HELPER" config-env)"`, `eval "$("$HELPER" init <slug>)"`, and `"$HELPER" inventory`.
2. Write `${PIPELINE_DIR}/brief.md` with the shared task contract (for candidates) and `${PIPELINE_DIR}/tasks/rubric.md` with 3 to 6 gradeable scoring criteria (for the judge only).
3. Run `"$HELPER" verify-handoff <slug> brief`.

### Step 2: Fan Out Candidates in Parallel
Resolve role profiles (`resolve-role`), compile one spec per candidate, and launch them concurrently in separate `new-child` worktrees via `${RUNTIME_ADAPTER_FILE}`:

```bash
eval "$("$HELPER" resolve-role sdd_coder)"
SPEC_A="$("$HELPER" render-spec "<slug>" "candidate-a" \
  --role executor \
  --skill "adr" \
  --input "brief.md" \
  --output "outputs/candidate-a.md" \
  --template output \
  --constraint "Produce one complete candidate solution in your worktree and document rejected alternatives in outputs/candidate-a.md")"

# Launch SPEC_A via ${RUNTIME_ADAPTER_FILE} using $AGENT, $MODEL_ARGS,
# worktree new-child --base-branch "<BASE_BRANCH>" --name "arena/<slug>-a",
# and title "[Arena A] <Title> [Pipeline: ${PIPELINE_DIR}] [Helper: ${HELPER}]".
```

Repeat for `candidate-b` using `eval "$("$HELPER" resolve-role worker)"` (distinct profile/model family), then wait per `WAKEUP_MODE`.
Verify both outputs with `"$HELPER" verify-handoff <slug> output "outputs/candidate-a.md"` and `"outputs/candidate-b.md"`.

### Step 3: Cross-Family Judge & Synthesis
Compile and dispatch `judge` (`--role critic --skill code_review --input brief.md,tasks/rubric.md,outputs/candidate-a.md,outputs/candidate-b.md --output review.md --template critic-review --constraint "READ_ONLY_PROJECT: score both candidates criterion-by-criterion, pick one base, and list exact grafts from the runner-up"`).
Verify `"$HELPER" verify-handoff <slug> output "review.md"`.

### Step 4: Present Pick, Grafts & Cleanup
Present the winning candidate branch, judge rationale, and proposed grafts for human confirmation before merging or releasing worktrees.
```

---

## 5. Testing Your Custom Workflow

Before running a live orchestration, dry-run discovery and spec compilation inside any Git repository:

```bash
HELPER="<path-to-orchestration-skill>/scripts/pipeline-helper.sh"

# 1. Confirm your workflow mode appears in the router catalog
"$HELPER" list-workflows

# 2. Confirm config, roles, capabilities, and packs are healthy
"$HELPER" doctor

# 3. Dry-run spec compilation for one stage and inspect the compiled file
eval "$("$HELPER" init test-custom-wf)"
SPEC="$("$HELPER" render-spec test-custom-wf candidate-a --role executor --template output --output outputs/candidate-a.md --constraint 'READ_ONLY_PROJECT')"
cat "$SPEC"
```

---

## 6. Agent-Assisted Workflow Creation

You can also ask your coding agent directly to scaffold a custom workflow for you:

```text
Read docs/creating-workflows.md and skills/orchestration/templates/workflow-template.md.
Create a custom workflow at ~/.config/orchestration/workflows/<name>.md for <describe your process>,
wire each stage with render-spec (--role, --skill, --template, --constraint),
and verify discovery with pipeline-helper.sh list-workflows and doctor.
```
