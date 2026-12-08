---
name: ship
description: >-
  Provider-agnostic Pull Request / Merge Request synthesis, branch publishing, and post-merge worktree cleanup.
  Auto-detects GitHub (gh), GitLab (glab), Bitbucket, or manual Git workflows.
  Works standalone or composed at the end of an orchestrated engineering workflow.
---

# Ship / Pull Request & Cleanup Skill

Use this skill when a verified branch is ready to be pushed, turned into a Pull Request / Merge Request, and cleaned up after merge.

---

## 1. Pre-Flight Checks

1. Verify working tree cleanliness (`git status --short`) and confirm you are on the target feature branch (not directly on the base branch).
2. Resolve the target `BASE_BRANCH`:
   - Prefer the explicitly requested base branch or `spec.md`'s `BASE_BRANCH`.
   - Otherwise auto-detect via `git symbolic-ref --quiet --short refs/remotes/origin/HEAD` (stripping `origin/`), falling back to `main` / `master`.
3. Detect the Git hosting provider (`PR_PROVIDER`):
   - Run this skill's `scripts/pipeline-hook.sh detect-provider` (which respects `git.pr_provider` in `~/.config/orchestration/config.json` and inspects `git remote get-url origin`):
     - `*github.com*` -> `github`
     - `*gitlab*` -> `gitlab`
     - `*bitbucket*` -> `bitbucket`
     - anything else -> `none`

---

## 2. Synthesize PR / MR Body

Prepare a concise PR description file (using `${PIPELINE_DIR}/pr-body.md` if orchestrated, or a temporary markdown file when standalone) covering:
1. **Summary & Motivation:** 1-3 bullets explaining what changed and why.
2. **Key Changes & Reused Assets:** Concise list of touched modules and any accepted ADRs.
3. **Verification Evidence:** Exact test/lint/typecheck/E2E commands run and outcomes (plus screenshot links if UI changed).
4. **Risks / Rollback Notes:** Migrations, env vars, or follow-ups if any.

---

## 3. Publish & Open PR / MR (Only After User Approval)

Never push or open a PR/MR without explicit user confirmation (such as Gate 2 sign-off or a direct ship command).

1. Push the branch:
   ```bash
   git push -u origin HEAD
   ```
2. Create the PR/MR according to `PR_PROVIDER`:
   - **`github` (when `gh` is installed):**
     ```bash
     gh pr create --base "<BASE_BRANCH>" --title "<concise title>" --body-file "<pr-body.md>"
     ```
   - **`gitlab` (when `glab` is installed):**
     ```bash
     glab mr create --target-branch "<BASE_BRANCH>" --title "<concise title>" --description "$(cat "<pr-body.md>")"
     ```
   - **`bitbucket` / `none` / CLI missing:**
     - Provide the pushed branch name, target base branch, and clickable path to `<pr-body.md>` so the user can open the PR/MR in their hosting UI.

---

## 4. Post-Merge Cleanup (Optional / On User Request)

After the PR/MR is merged:
1. Remove the temporary Git worktree (`git worktree remove <worktree-path>`).
2. Delete the merged local branch (`git branch -d <branch-name>`).
3. Remove the completed pipeline artifact folder (`${PIPELINE_DIR}`) if no longer needed.
