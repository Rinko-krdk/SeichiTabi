# SeichiTabi 1.0 roadmap

This is maintained project state, not a session journal. Status is based on source plus explicitly recorded checks. Update only when meaningful status, blockers or acceptance evidence changes.

## Completed and verified

- Repository audit: Debug simulator build passed on Xcode 27.0; the template `SeichiTabiTests/example()` ran successfully on an iOS 26.5 simulator. This verifies toolchain/test entry, not business behavior. UI tests and coverage measurement were not run.

- Visit Log entry/save checks: Debug simulator build passed on Xcode 27.0; VisitLogTests passed on iPhone 17 Pro / iOS 26.5 (4 test functions, 7 parameter-expanded cases). Coverage includes selection/cancellation state, field persistence and progress, four failure/retry combinations, and reopening an isolated disk store. Interactive UI and legacy-store compatibility are not verified.

- Workflow migration: repository instructions, README, architecture and roadmap consolidated; global Daily Starter/Wrap-up Skills installed and statically validated. Documentation links, source/staging preservation and self-run session-output checks passed. Daily Starter discovery and execution were confirmed in a fresh session; fresh-session Wrap-up execution remains unverified.

## Implemented but requiring verification

- Plan creation/deletion and completion/reopening; spot creation/editing/deletion; favorites and visited flags.
- Ongoing plan selection, dashboard progress, start/end actions; completed-plan history and search.
- Plan and spot map previews/details; remote image display.
- Anitabi import service, decoding and model mapping. Live API behavior, malformed payloads, error handling and offline behavior need checks.
- SwiftData disk storage. Relaunch, relationship deletion and upgrade behavior need focused tests.

## Active Development — Ready / Ongoing refinement

Objective: provide a consistent Ready page, resumable plans and an active map. Implementation is complete; developer acceptance checks remain pending below.

Implemented:

- Ready now scrolls and reuses the plan card, a shared progress component and a prominent Start/Resume action. Switch Plan remains secondary; no-plan and no-spot states explain the next step, and empty plans cannot start.
- Plans persist hasStarted (default false) alongside isCompleted; status is pending/ongoing/completed with completion taking precedence. Start/Resume explicitly saves before opening a session. Stop returns to Ready without clearing visit data or moving the plan to History. Multiple plans can remain ongoing; restart returns to Ready and fallback selection prefers ongoing plans by date.
- Completion is a confirmed menu action; plan detail uses the same status-saving service for completion and reopening. Reopening resets to pending and retains spots/logs. Save errors restore only the original flags, preserve the current session and report failure.
- Active Ongoing contains an interactive map plus an expanded view. Shared plan maps filter invalid/non-finite coordinates, show an empty state when needed and distinguish visit status in Ongoing. Visit-only changes do not reset framing.

Verification:

- Generic iOS Simulator-target app build and unit-test build-for-testing passed on Xcode 27.0. Neither launches Simulator. The prior PlanStatus/Equatable actor-isolation warning no longer appears after explicitly making the value enum nonisolated.
- `python3 scripts/test_host.py` passed: 17 test functions across Ongoing, map, migration and existing VisitLog suites on macOS (including the parameterized failure cases). Tests cover transitions, progress/log preservation, independent ongoing plans, invalid starts, completion/history/reopening, failure recovery, disk reopening, deleting a stopped plan without logs and coordinate filtering.
- The migration test opens a snapshot of the pre-hasStarted working schema (with VisitLog) and verifies retained plan IDs/status, spots and visit logs after adding the defaulted field. This passed on macOS; iOS migration and older pre-VisitLog stores remain unverified. Log deletion semantics remain deferred.
- No Simulator-dependent tests or interactive UI checks were executed in this work. macOS results are not iOS runtime acceptance.

Pending developer acceptance: Start → Stop → Resume with existing progress; switch between multiple ongoing plans; force-quit/relaunch into Ready; complete to History and reopen to pending; pan/zoom and expand maps, including invalid-coordinate data; confirm dark appearance, large text and iPad layouts. For iOS unit tests, use the developer-run command in README. Pending manual checks do not block further implementation.

Next actions: collect developer test results and address concrete issues, then return to VisitLog record display. Camera/photos remain outside this change.

## In progress: M1 — Text/date Visit Log vertical slice

Check-in connects to the selected spot's editor and explicitly saves date, notes and rating with failure recovery, visible error feedback and retry. Cancel paths only dismiss the editor. Save failure restores the original visited flag and removes the new log while preserving existing logs and unrelated pending changes. Saved-log display and the remaining acceptance checks are still unfinished.

Automated verification covers selection/cancellation state, save/reload and progress, failure/retry with and without prior logs and visited status, and isolated disk-store reopening. It does not exercise the actual Cancel button, swipe dismissal, fresh drafts, error alerts or visual progress updates. Interactive checks remain pending developer testing. Going forward, the developer owns manual Simulator/device checks; agents do not request Simulator access or run Simulator-dependent tests unless explicitly requested (see AGENTS).

Remaining work:

1. Developer: manually verify correct spot presentation, Cancel/swipe dismissal, draft reset on reopening, error feedback and visible progress updates. Include small/large text, dark appearance and iPad checks; this is pending acceptance, not a blocker to further implementation.
2. Show saved logs from spot detail; defer richer global history until this works.
3. Define log deletion semantics and test spot/plan deletion. Current rule: log saving marks visited, manual visited changes remain available, and visited spots cannot check in again.
4. Add representative preview data and verify pre-VisitLog store upgrades without resetting user data.

Acceptance: correct spot opens; a log can be saved and viewed after relaunch; failure does not report success; progress updates correctly; deleting a spot/plan has defined tested log behavior; existing stores remain safe. No photos required for this milestone.

Next focused task: implement saved-log display and settle deletion/legacy-store behavior; the developer will verify the entry/save UI separately. No feature implementation is authorized by this roadmap alone.

## Planned

### M2 — Reliable local planning and verification

- Replace placeholder coordinate entry; reject latitude outside ±90 and longitude outside ±180, including imported values.
- Add business tests for progress, completion, history filtering and API mapping/error handling; make dependencies injectable only where needed for tests.
- Verify legacy-store upgrade with fixtures and decide whether explicit schema versioning is needed. Do not require resetting user data.
- Confirm Ongoing restart/status behavior on iOS using the developer acceptance checks above.
- Confirm intended deployment target and test iPhone/iPad layouts.
- Add a shared scheme and minimal build/test CI when the business test baseline is useful.

Acceptance: meaningful automated tests pass, invalid coordinates cannot be saved, old data is preserved, and the primary local workflow passes a documented simulator/manual smoke check.

### M3 — Remaining 1.0 product scope

Preserve these earlier product goals as planned, not implemented: plan metadata editing, independent anime/site organization, user location and nearby detection, camera reference with adjustable overlay, and visit photos. Confirm the smallest useful scope before each milestone; do not redesign current models merely to match the old speculative schema. Validate permission denial, device behavior and data storage as each capability is added.

1.0 acceptance: a user can plan, locate a destination, record and revisit a visit reliably; the agreed camera/reference and anime organization scope is usable; local data survives relaunch and supported upgrades; clean-checkout build and primary user flows are verified.

Deferred beyond core 1.0: cloud sync, achievements, automatic route optimization, social features, Android, and reusable templates unless explicitly reprioritized. Location reminders remain optional.

## Known bugs and technical debt

- AddSpotView saves latitude/longitude 100/100 without coordinate inputs; editing/import also lacks coordinate range validation. Preview data includes the same invalid latitude.
- Spot/log relationships have no explicit inverse/delete policy; orphaning, deletion and old-store behavior are risks requiring tests, not confirmed runtime failures.
- isVisited and logs can disagree by the current manual-visited rule. Ongoing plan status now persists; the currently opened session and selected plan are intentionally temporary.
- VisitLog has focused business tests; other features still lack business assertions. UI tests remain launch/screenshot/performance templates. No measured coverage, checked-in shared scheme/test plan or CI baseline.
- Plan map framing is shared; spot-map presentation still has duplication. Import dependencies are hardcoded and requests can overlap; retry/cancellation behavior needs review.

## Session handoffs

Read this roadmap with Git status/diff and relevant source. Preserve pre-existing changes. For committed implementation history use Git; for enduring design decisions use ARCHITECTURE. Personal session notes are generated for manual Obsidian archiving, never stored as a project journal.
