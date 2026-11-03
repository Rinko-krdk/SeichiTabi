# SeichiTabi 1.0 roadmap

This is maintained project state, not a session journal. Status is based on source plus explicitly recorded checks. Update only when meaningful status, blockers or acceptance evidence changes.

## Completed and verified

- Repository audit: Debug simulator build passed on Xcode 27.0; the template `SeichiTabiTests/example()` ran successfully on an iOS 26.5 simulator. This verifies toolchain/test entry, not business behavior. UI tests and coverage measurement were not run.

- Workflow migration: repository instructions, README, architecture and roadmap consolidated; global Daily Starter/Wrap-up Skills installed and statically validated. Documentation links, source/staging preservation and self-run session-output checks passed. Daily Starter discovery and execution were confirmed in a fresh session; fresh-session Wrap-up execution remains unverified.

## Implemented but requiring verification

- Plan creation/deletion and completion/reopening; spot creation/editing/deletion; favorites and visited flags.
- Ongoing plan selection, dashboard progress, start/end actions; completed-plan history and search.
- Plan and spot map previews/details; remote image display.
- Anitabi import service, decoding and model mapping. Live API behavior, malformed payloads, error handling and offline behavior need checks.
- SwiftData disk storage. Relaunch, relationship deletion and upgrade behavior need focused tests.

## In progress: M1 — Text/date Visit Log vertical slice

VisitLog implementation is unfinished local work and is excluded from the documentation commit: model, spot.visitLogs, schema registration, editor and check-in state. A clean checkout still uses direct visited-flag check-in. Model/editor files had empty staged versions at migration baseline; inspect staging deliberately before any future feature commit.

Remaining work:

1. Retain the selected spot and present its editor from check-in; cancellation must not change visited/log state.
2. Save date, notes and rating with visible failure handling; mark visited on successful persistence.
3. Show saved logs from spot detail; defer richer global history until this works.
4. Define visited/log consistency and log deletion semantics; keep changes proportional.
5. Add representative preview data and automated relationship/save-reload tests using isolated stores.

Acceptance: correct spot opens; a log can be saved and viewed after relaunch; failure does not report success; progress updates correctly; deleting a spot/plan has defined tested log behavior; existing stores remain safe. No photos required for this milestone.

Next focused task: implement the check-in/editor connection and its cancellation behavior, then complete saving/display and persistence verification. No feature implementation is authorized by this roadmap alone.

## Planned

### M2 — Reliable local planning and verification

- Replace placeholder coordinate entry; reject latitude outside ±90 and longitude outside ±180, including imported values.
- Add business tests for progress, completion, history filtering and API mapping/error handling; make dependencies injectable only where needed for tests.
- Verify legacy-store upgrade with fixtures and decide whether explicit schema versioning is needed. Do not require resetting user data.
- Decide whether ongoing trips should resume after restart, then implement/test the chosen behavior.
- Resolve the actor-isolation warning; confirm intended deployment target and test iPhone/iPad layouts.
- Add a shared scheme and minimal build/test CI when the business test baseline is useful.

Acceptance: meaningful automated tests pass, invalid coordinates cannot be saved, old data is preserved, and the primary local workflow passes a documented simulator/manual smoke check.

### M3 — Remaining 1.0 product scope

Preserve these earlier product goals as planned, not implemented: plan metadata editing, independent anime/site organization, user location and nearby detection, camera reference with adjustable overlay, and visit photos. Confirm the smallest useful scope before each milestone; do not redesign current models merely to match the old speculative schema. Validate permission denial, device behavior and data storage as each capability is added.

1.0 acceptance: a user can plan, locate a destination, record and revisit a visit reliably; the agreed camera/reference and anime organization scope is usable; local data survives relaunch and supported upgrades; clean-checkout build and primary user flows are verified.

Deferred beyond core 1.0: cloud sync, achievements, automatic route optimization, social features, Android, and reusable templates unless explicitly reprioritized. Location reminders remain optional.

## Known bugs and technical debt

- Unfinished local Visit Log disconnect: check-in only sets an unused presentation Boolean, so it no longer marks visited or opens the editor. Committed check-in still marks visited directly.
- AddSpotView saves latitude/longitude 100/100 without coordinate inputs; editing/import also lacks coordinate range validation. Preview data includes the same invalid latitude.
- The unfinished local VisitLogEditorView suppresses save errors and dismisses after mutating visited/log state.
- The unfinished local spot/log relationships have no explicit inverse/delete policy; orphaning, deletion and old-store behavior are risks requiring tests, not confirmed runtime failures.
- In the unfinished local implementation, isVisited and logs can disagree. Ongoing selection/start state is temporary in committed code too.
- PilgrimagePlan.status produced an actor-isolated Equatable warning in the audit build, flagged as a future Swift 6 language-mode error.
- Tests are templates with no business assertions. No measured coverage, checked-in shared scheme/test plan or CI baseline.
- Map region calculations are duplicated. Import dependencies are hardcoded and requests can overlap; retry/cancellation behavior needs review.

## Session handoffs

Read this roadmap with Git status/diff and relevant source. Preserve pre-existing changes. For committed implementation history use Git; for enduring design decisions use ARCHITECTURE. Personal session notes are generated for manual Obsidian archiving, never stored as a project journal.
