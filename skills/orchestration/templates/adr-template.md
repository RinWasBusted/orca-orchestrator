# <Short Title of Decision>

- **Status:** `Proposed` <!-- Lifecycle: Proposed | Accepted | Deprecated | Superseded by [YYYYMMDD-slug.md](YYYYMMDD-slug.md) -->
- **Date:** `<YYYY-MM-DD>`
- **Related Spec:** `.pipeline/<feature-slug>/spec.md` (PR / Feature: `<feature-slug>`)
- **Supersedes:** `NONE` <!-- Or link to previous ADR file, e.g., [20261001-old-choice.md](20261001-old-choice.md) -->

---

## 1. Context and Problem Statement
<2-4 sentences describing the technical/product context, system constraints, and the specific architectural problem being solved.>

## 2. Decision Drivers
- <Driver 1: e.g., Latency target < 50ms p95>
- <Driver 2: e.g., Offline-first sync requirement on mobile>
- <Driver 3: e.g., Team maintainability / operational cost constraint>

## 3. Considered Options
1. **<Option A - Chosen>:** <1-line summary>
   - *Good:* <Key benefit>
   - *Bad:* <Trade-off / cost>
2. **<Option B - Rejected>:** <1-line summary>
   - *Good:* <Key benefit>
   - *Rejected because:* <Explicit reason so future agents do not re-propose this option>

## 4. Decision Outcome
Chosen option: **"<Option A>"**, because <1-2 sentences tying the choice directly to the Decision Drivers>.

### Consequences
- **Good:** <Positive impact or risk mitigated>
- **Bad:** <Accepted technical debt, complexity, or operational trade-off>

## 5. Architectural Invariants (Verifiable Constraints)
> **For Coder, Tester & Reviewer:** Concrete rules that code and tests MUST enforce going forward.
- <e.g., All persistent state mutations MUST go through `src/repositories/*`; UI components MUST NOT query SQLite directly.>
- <e.g., Do NOT install `<rejected-library>`; use `<chosen-library>` only.>
