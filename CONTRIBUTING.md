# Contributing

Contributions that strengthen harness portability, test rigor, or verification scripts are welcome.

## Development Workflow

1. Fork and clone the repository.
2. Link skills locally for live iteration across harnesses:
   ```bash
   ./scripts/link-skills.sh
   ```
3. Run the full verification suite before opening a PR:
   ```bash
   npm run ci
   ```

## Standards for Skill Changes

- Keep `SKILL.md` YAML frontmatter valid (`name` and `description` quoted or block-scalar formatted when colons appear).
- Keep playbooks vendor-neutral and capability-based; document harness-specific differences in [docs/harness-adapters.md](./docs/harness-adapters.md).
- Every new guardrail in `pipeline-helper.sh` must include an integration test case in [tests/test-pipeline-helper.sh](./tests/test-pipeline-helper.sh).
