# SeichiTabi agent instructions

SeichiTabi is an iOS anime pilgrimage planner using SwiftUI, Observation, SwiftData and MapKit. Read [architecture](docs/ARCHITECTURE.md) and the relevant [roadmap](docs/ROADMAP.md) milestone before substantial work. Verify claims against source and Git; roadmap entries are not proof of runtime behavior.

## Architecture and ownership

- Preserve the existing lightweight MVVM architecture and source directories.
- Models describe persisted domain data. Views own UI composition, bindings, `@Query` and currently some ModelContext mutations. ViewModels own presentation state and coordinate actions. Services encapsulate external APIs/framework work. The import repository currently maps DTOs to models; it is not a persistence abstraction.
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

### Risk-based testing

- Add or update automated tests alongside implementation when they provide meaningful regression protection. Inspect existing tests before creating test files; prefer extending the relevant suite.
- Prioritize business logic, persistence, migrations, API parsing, data transformations and complex state transitions. Add regression tests for reproducible bugs when feasible. For persistence changes include save/reload, relationships and deletion checks; for maps include empty and invalid-coordinate cases.
- Do not add tests solely to increase coverage or test-file counts. Avoid redundant tests and tests that merely verify mock behavior. UI styling and simple layout changes generally do not require new unit tests.
- Preserve valuable existing tests. Do not delete or reorganize tests without a clear justification.

Validation workflow:

1. Identify impacted functionality and existing tests.
2. Implement changes and add or update necessary tests.
3. Use README commands to run relevant available tests and checks; resolve failures.
4. Run broader regression tests when shared or critical components are affected, subject to the Simulator restrictions below. Inspect the final diff.
5. Report passed, failed, blocked and unexecuted checks separately, along with untested areas and remaining risks. Manual/device checks remain necessary where automation cannot establish behavior.

### SeichiTabi feature-development verification

- This project-specific rule applies to `$feature-development` and other development workflows: the developer owns all manual Simulator/device testing.
- Do not launch or control Simulator, request Simulator access/permissions, or run Simulator-dependent tests unless the user explicitly requests that testing. A generic simulator-target build is allowed; it compiles the app without running it in Simulator.
- Run available builds, static checks and automated tests that do not require Simulator access. Continue adding meaningful tests when warranted; if they require Simulator, leave execution to the developer and report them as not run with the relevant command.
- Provide a concise manual checklist for affected interactions. Pending developer testing must remain explicit, but does not block completing implementation or trigger repeated access/approval requests. Do not claim these checks passed without results from the developer.

Preserve pre-existing changes, including staged content. Do not commit, push, change remotes or perform destructive operations without explicit authorization.

## Documentation and session workflow

- README: setup, commands and project entry points.
- ARCHITECTURE: actual architecture and significant decisions; label proposals.
- ROADMAP: meaningful progress, acceptance criteria, blockers and next steps. Separate implemented from verified.
- Follow the lightweight [SDD guide](specs/README.md): read applicable current behavior specs, active changes, architecture and roadmap before substantial work. Coverage is incremental; consult existing documents for modules without a spec.
- `specs/` holds confirmed expected behavior; `changes/` holds proposed/active deltas using the [change workflow and template](changes/README.md). Source and tests establish implementation evidence. Surface conflicts rather than silently treating any one document or code as product approval.
- Choose full, lightweight or direct work using the [change classification and SDD lifecycle](changes/README.md#何时使用-sdd). Do not generate specs, proposals or placeholder directories for every edit. An approved active change is a delta to the current spec; read both, surface conflicts and return requirement problems to Specify rather than rewriting expectations to match code.
- Verify implementation against acceptance criteria, report unexecuted checks and keep incomplete work awaiting acceptance. Sync specs to final accepted behavior and archive only with explicit authorization (including authorization already given); preserve enduring design decisions in docs. See the change workflow for completion conditions.
- When available, use spec-development for requirements/plan quality, feature-development for implementation and change-review for a separate implementation review; these responsibilities do not require copying Skill procedures into project documents. Check installed Skills before use; the repository workflow also works without them.
- Use global `$daily-starter` and `$wrap-up` when requested; do not duplicate their procedures here.
- Session flow: optional Daily Starter → task selection → proportionate SDD lifecycle → optional Wrap-up → separately authorized commit/push. Session boundaries do not automatically advance a change's approval or acceptance status.
- Do not create or maintain a repository development journal. Git records committed changes; personal session notes belong in Obsidian and are copied manually.
