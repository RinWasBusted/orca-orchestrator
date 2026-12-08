# Contributing

Contributions that make multi-agent, multi-harness workflows and agent coordination easier to author, strengthen portability, or improve verification scripts are welcome (see [VISION.md](./VISION.md)).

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
- Keep playbooks vendor-neutral and capability-based; document host harness differences in [docs/harness-adapters.md](./docs/harness-adapters.md) and avoid adding unnecessary coupling to any single coordinator CLI inside roles, templates, or standalone skills.
- Every new guardrail in `pipeline-helper.sh` must include an integration test case in [tests/test-pipeline-helper.sh](./tests/test-pipeline-helper.sh).
