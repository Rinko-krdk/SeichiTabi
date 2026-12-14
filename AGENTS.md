# SeichiTabi agent instructions

SeichiTabi is an iOS anime pilgrimage planner using SwiftUI, Observation, SwiftData and MapKit. Read [architecture](docs/ARCHITECTURE.md) and the relevant [roadmap](docs/ROADMAP.md) milestone before substantial work. Verify claims against source and Git; roadmap entries are not proof of runtime behavior.

## Architecture and ownership

- Preserve the existing lightweight MVVM architecture and source directories.
- Models describe persisted domain data. Views own UI composition, bindings, `@Query` and currently some ModelContext mutations. ViewModels own presentation state and coordinate actions. Services encapsulate external APIs/framework work. Atlas catalogue entries stay outside SwiftData. Saving a spot copies a snapshot into SavedPlace using its composite Anitabi key.
- Components are reusable presentation; utilities are small supporting functions. Add layers only for a concrete maintenance need.
- Prefer focused, explainable changes and existing Apple frameworks. Explain a new dependency's need and trade-offs before adding it; avoid unrelated upgrades.
- The developer retains ownership of core logic. Explain significant state transitions, data flow, persistence rules and design decisions. Respect requests for guidance or partial implementation.

## Persistence and data integrity

- Trace model → context → mutation → save/observation → UI when debugging SwiftData.
- Review relationship ownership, inverses and delete rules before model changes. Test deletion and save/reload behavior with isolated stores; do not reset existing user data to hide migration problems.
- Review compatibility with existing stores for schema changes. Do not assume a successful build verifies migration or persistence.
- Distinguish durable state from temporary UI state. Define consistency rules for `isVisited` and Visit Logs before changing either.
- Report save failures to the user when implementing persistence flows; do not silently treat failure as success.

## Planning and verification

Keep minor fixes lightweight. For significant features, persistence changes or refactors, explain scope, acceptance criteria, affected layers and verification before editing. Proceed within existing authorization; respect explicit approval gates.

### Risk-based validation

Choose the lowest level that covers the actual risk. Raise it if checks reveal unexpected failures, wider impact or higher risk. Use [README](README.md#environment) for applicable commands.

| Level | When | Checks |
|---|---|---|
| V0 — Inspection | Read-only audits and reviews, code analysis, planning, docs-only edits | Inspect relevant evidence. For edits, check the diff, affected links and consistency. Skip tests and builds by default. |
| V1 — Targeted | Routine features, bug fixes, UI adjustments | Run relevant tests and build incrementally when needed. |
| V2 — Integration | Core algorithm changes, cross-module changes, major refactors, milestone closeout | Run the full applicable test suite and necessary integration checks. |
| V3 — Release | Formal releases and release candidates | Build clean, run full regression, inspect deliverables and verify channel requirements, including version and signing where applicable. Use a clean clone when checkout reproducibility is part of acceptance. |

Use a full architecture review only when the task requires a system-level decision or addresses a structural risk. Milestone closeout records meaningful acceptance evidence and gaps in the existing roadmap. Release builds, artifact inspection, and version or signing checks belong to release work or a change that directly puts them at risk.

For routine work, report what changed, the checks run and their results, and important risks or manual checks. Report failures and blockers, and call out omitted checks when they affect risk or acceptance.

### Risk-based testing

- Add or update automated tests alongside implementation when they provide meaningful regression protection. Inspect existing tests before creating test files; prefer extending the relevant suite.
- Prioritize business logic, persistence, migrations, API parsing, data transformations and complex state transitions. Add regression tests for reproducible bugs when feasible. For persistence changes include save/reload, relationships and deletion checks; for maps include empty and invalid-coordinate cases.
- Do not add tests solely to increase coverage or test-file counts. Avoid redundant tests and tests that merely verify mock behavior. UI styling and simple layout changes generally do not require new unit tests.
- Preserve valuable existing tests. Do not delete or reorganize tests without a clear justification.

### SeichiTabi feature-development verification

- This project-specific rule applies to `$feature-development` and other development workflows: the developer owns all manual Simulator/device testing.
- Do not launch or control Simulator, request Simulator access/permissions, or run Simulator-dependent tests unless the user explicitly requests that testing. A generic simulator-target build is allowed; it compiles the app without running it in Simulator.
- Run the checks called for by the selected level within these limits. For required Simulator-dependent tests, leave execution to the developer and provide the relevant command.
- For interactions that need manual acceptance, provide a concise checklist. Keep pending acceptance explicit and continue authorized implementation work. Claim manual checks passed only with developer results.

Preserve pre-existing changes, including staged content. Do not commit, push, change remotes or perform destructive operations without explicit authorization.

## Documentation and session workflow

- README: setup, commands and project entry points.
- ARCHITECTURE: actual architecture and significant decisions; label proposals.
- ROADMAP: meaningful progress, acceptance criteria, blockers and next steps. Separate implemented from verified.
- Follow the lightweight [SDD guide](specs/README.md): read applicable current behavior specs, active changes, architecture and roadmap before substantial work. Coverage is incremental; consult existing documents for modules without a spec.
- `specs/` holds confirmed expected behavior; `changes/` holds proposed/active deltas using the [change workflow and template](changes/README.md). Source and tests establish implementation evidence. Surface conflicts rather than silently treating any one document or code as product approval.
- Choose full, lightweight or direct work using the [change classification and SDD lifecycle](changes/README.md#何时使用-sdd). Do not generate specs, proposals or placeholder directories for every edit. An approved active change is a delta to the current spec; read both, surface conflicts and return requirement problems to Specify rather than rewriting expectations to match code.
- Verify implementation against applicable acceptance criteria and keep work with outstanding acceptance checks awaiting acceptance. Sync specs to final accepted behavior and archive only with explicit authorization (including authorization already given); preserve enduring design decisions in docs. See the change workflow for completion conditions.
- Use the relevant Skill when needed: spec-development for requirements and plans, feature-development for implementation, and change-review for independent review. Follow the repo workflow when a Skill is unavailable.
- Use global `$daily-starter` and `$wrap-up` when requested; do not duplicate their procedures here.
- Session flow: optional Daily Starter → task selection → proportionate SDD lifecycle → optional Wrap-up → separately authorized commit/push. Session boundaries do not automatically advance a change's approval or acceptance status.
- Do not create or maintain a repository development journal. Git records committed changes; personal session notes belong in Obsidian and are copied manually.
