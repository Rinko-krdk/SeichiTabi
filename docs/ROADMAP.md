# SeichiTabi 1.0 roadmap

This is maintained project state, not a session journal. Status is based on source plus explicitly recorded checks. Update only when meaningful status, blockers or acceptance evidence changes. Current expected behavior is being documented incrementally in [specs](../specs/README.md); proposed and active behavior changes belong in [changes](../changes/README.md). Historical milestones below are not a complete or necessarily current behavior specification.

## Product direction

SeichiTabi helps anime pilgrims turn a list of places into a feasible day. The primary flow is **find places → set constraints → review and adjust the route → check in**. Anitabi and Apple Maps support discovery and coordinate entry. One-tap check-in records the date and updates trip progress.

## Active Development — Spatial pilgrimage planning preview

The developer approved spatial-first planning. Plan Detail exposes **Preview Pilgrimage Planning** alongside **Plan Route**. The spatial preview recommends walking groups, keeps user edits and locks during refresh, previews reoptimization before applying it, shows known walking costs and route geometry, and opens external maps between groups. Saved arrangements preserve existing route settings. Backups carry v3 only when they contain a spatial arrangement.

192 tests across 29 macOS host suites and generic iOS build-for-testing passed. The offline benchmark covers 5-point exhaustive comparisons, 10/20/50-point scenarios and a 100-point stress case. The preview supports up to 10 points per recommendation pending device and provider validation. The default-entry switch and legacy timetable retirement follow acceptance. [Behavior and acceptance](../changes/spatial-pilgrimage-planning/proposal.md) · [Benchmark](../changes/spatial-pilgrimage-planning/benchmark-results.md) · [Remaining checks](../changes/spatial-pilgrimage-planning/tasks.md)

<a id="active-development--single-day-route-planning"></a>

## Current implementation — Single-day walking route planning

The [interaction specification](../changes/route-planning-interaction.md) defines the walking release. Plan Detail opens **Plan Route** to edit trip times, endpoints and constraints for up to five included candidates. Generation uses a Valhalla pedestrian matrix with the exact solver from the [offline prototype](../changes/route-planning-prototype.md). The itinerary presents timed visits and omitted optional candidates. Start, finish, departure and latest arrival are saved per plan. Stop constraints, the selected time zone and the itinerary are session-only.

- **Recorded verification for `bad5701`.** The macOS host run passed 143 tests across 24 suites. The Debug generic iOS Simulator-target `build-for-testing`, configured Release build and `git diff --check` passed. The built bundles contained the expected Valhalla endpoint settings.
- **Route settings verification.** The macOS host run passed 145 tests across 24 suites, including the prior store upgrade, save and reopen, failure recovery, Spot deletion and backup round-trip. Generic iOS Simulator-target `build-for-testing` passed. The developer accepted route settings persistence on 2026-12-03. Device and individual scenario results were unrecorded.
- **Live provider verification on macOS.** A direct probe returned 1,085 and 1,129 seconds for the two directions between the Tokyo Station and Imperial Palace East Gardens area coordinates. An integration probe then ran the app's ETA service, generation coordinator and solver with one included stop in that area. One request supplied all three required leg estimates, and the resulting itinerary arrived at 09:36 after 21 minutes of walking and 15 minutes at the stop. That run took 1.87 seconds. Interactive iOS acceptance remains pending.
- **Next — iOS acceptance and targeted fixes.** Use a Debug build and a familiar walking plan with three to five candidates. Check the visit window and arrival deadline, edit constraints and regenerate, cancel an in-flight request, and retry after a network failure. Record the device, iOS version, first and repeat generation times, and any throttling observed. Use the results to prioritize fixes and evaluate any increase to the five-stop limit. [Developer checklist](../changes/route-planning-interaction.md#开发者验收)
- **Release configuration.** The checked-in Release matrix URL is empty. Shipping live walking estimates requires selecting and configuring a Release endpoint, then verifying generation from a build using that endpoint. [Build settings](../README.md#environment)
- **Later scope.** Persisting additional route constraints or results, map polylines and additional travel modes remain later milestones.

## Hierarchical route redesign — M4 preview awaiting acceptance

M2 is accepted as the current development baseline; human M1/M2 review remains pending. M3 adds a replaceable TransitCostProvider, a native MapKit ETA adapter disabled from verified status by default, manual and explicitly simulated costs, exact-time query orchestration, and a pure global schedule evaluator. Ordinary recalculation preserves cluster membership/order; explicit global proposals preserve locked arrangements. Small walking instances now default to dense acquisition, retaining sparse/refinement as explicit alternatives without a new production size threshold.

M3 host regression and generic iOS test-target compilation passed. Its offline benchmark covers low-frequency missed departures, windows/deadlines, failures, manual costs and bounded sampling. MapKit iPhone coverage and timetable sensitivity remain unverified. The [M3 report](../changes/route-planning-redesign/m3-results.md) and [device procedure](../changes/route-planning-redesign/m3-mapkit-validation.md) record the evidence and open checks.

M4 adds **Preview Grouped Route** in the existing Plan Route form. It shows walking groups, transfers and estimate sources, supports retry and manual transfer durations, and opens Apple Maps or Google Maps with each connection's endpoints. MapKit estimates remain unverified pending device evidence. **Generate Route** still opens the walking itinerary. Device acceptance and M5's editing, storage and default-entry switch remain pending. [M4 acceptance checklist](../changes/route-planning-redesign/tasks.md#m4-分层预览实施进度)

## Completed and verified

- Repository audit: Debug simulator build passed on Xcode 27.0; the template `SeichiTabiTests/example()` ran successfully on an iOS 26.5 simulator. This verifies toolchain/test entry, not business behavior. UI tests and coverage measurement were not run.

- Historical Visit Log form checks: Debug simulator build passed on Xcode 27.0; VisitLogTests passed on iPhone 17 Pro / iOS 26.5 (4 test functions, 7 parameter-expanded cases). The form was subsequently replaced by one-tap check-in.

- Workflow migration: repository instructions, README, architecture and roadmap consolidated; global Daily Starter/Wrap-up Skills installed and statically validated. Documentation links, source/staging preservation and self-run session-output checks passed. Daily Starter discovery and execution were confirmed in a fresh session; fresh-session Wrap-up execution remains unverified.

## Implemented but requiring verification

- [Edit Plan and Edit Spot autosave](../changes/editor-autosave.md): per-field editing, paired coordinate saves and close-time recovery are implemented. The macOS host run passed 122 tests across 22 suites, and the generic iOS build and test-target compilation passed. Keyboard focus, close gestures and photo interactions remain developer acceptance work.
- [Spot and check-in simplification](../changes/spot-check-in-simplification.md): generic iOS build-for-testing passed. The macOS host run passed 116 tests across 21 suites, including cleanup and retry on a saved old store, direct pre-VisitLog upgrade, v1 restore, v2 backup round-trip, duplicate check-in prevention and reopening. iOS store upgrade, check-in, error presentation and restore UI remain developer acceptance work.
- Settings tab with a persisted System/Light/Dark appearance preference, applied at the shared app root. Generic iOS Simulator-target build passed without launching Simulator; switching between all options, following device appearance, sheet presentation, relaunch retention and large-text/iPad layouts remain developer-run.
- Plan creation/deletion and completion/reopening; spot creation/editing/deletion; favorites and visited flags.
- Ongoing plan selection, dashboard progress, start/end actions; completed-plan history and search.
- Plan and spot map previews/details; remote image display.
- Plan Detail supports [Anitabi single-spot selection](../changes/anitabi-spot-selection.md) with manual coordinate completion and a work-map fallback. The developer tried the flow and reported positive feedback. Detailed device scenarios and target-network availability remain unrecorded. The earlier batch import entries remain hidden.
- SwiftData disk storage has focused macOS save/reopen, relationship deletion and migration tests. iOS runtime, UI and broader historical upgrades remain pending.

## Supporting workflow — Visit photos and comparisons

Historical milestone. The [Spot and check-in simplification](../changes/spot-check-in-simplification.md) supersedes these flows. Entries below preserve prior implementation and verification records.

Tap-to-focus state fix: explicit manual focus is tracked separately from the device’s locked focus mode, which can also result from one-shot autofocus. Generic simulator-target build-for-testing passed without running Simulator; 100 macOS host test functions across 19 suites passed, including repeated automatic-focus eligibility and manual/reset transitions. Device testing remains pending for repeated taps, automatic and manual focus transitions, reference visible/hidden, orientations and actual focus results.

Interactive zoom refinement implemented: dial drag sends coalesced latest-value device updates, presets use interruptible ramps, and device zoom KVO updates the interface. Capture waits for pending input and freezes an active ramp at the current factor; stop/interruption invalidates pending work. 99 macOS host test functions passed across 19 suites, including coalescing, failure/retry and stale callback cases; generic simulator-target build-for-testing passed without running Simulator. Real-device acceptance pending: drag response and rate, rapid preset/drag transitions, capture mid-ramp, interruption/background/restart, VoiceOver and device-specific zoom limits.

The interaction description below records the prior release-to-apply implementation.

Camera interaction refinement implemented: hidden-reference gesture protection, left-edge return, device-range zoom presets and a long-press semicircular dial, and locked-device zoom ramps with completion observation. EV is removed from the zoom row and remains in the controls panel. 96 macOS host test functions passed across 19 suites, including hidden-reference transforms and preset range boundaries. Generic iOS Simulator-target build-for-testing is compiled without running Simulator. Developer device checks remain pending for edge-swipe conflicts, hidden-reference drag/pinch and tap-to-focus, dial accessibility/drag/release, ramp completion/interruption, framing, orientation and device zoom limits.

Earlier AVFoundation workflow: camera entry restored with reference overlay, on-device capability-aware controls and explicit photo confirmation. Interrupted captures invalidate pending UI results; in-app captured JPEGs are bounded to 3000 pixels instead of 1600, while library imports remain at 1600. No schema changes. Generic simulator-target build-for-testing passed without launching Simulator; 94 macOS host test functions across 19 suites passed, including interrupted capture and the updated encoding limit. Actual hardware behavior is unverified. Developer: check permissions/denial and retry, capture/review/cancel/retake, interruption and background, reference alignment and framing, manual controls, orientation, photo quality, storage and iPad/large text.

Previous manual Camera / library workflow below is historical.

Manual Camera workflow checklist: the user opens the standalone iPhone Camera manually from Control Center or the Home Screen, returns to the record editor and selects a photo from the library for comparison. The app does not directly launch Camera or receive a captured photo. Verify switching away/back with an unsaved draft, selecting/replacing/cancelling a photo, snapshots, save/relaunch and comparisons on device. The previous system-picker workflow below is historical.

Earlier system-picker workflow: UIImagePickerController replaced the custom camera entry point. Reference is shown before capture and beside the confirmed photo afterwards; retake/cancel preserves the prior draft, and explicit Visit Log save remains the only persistence step. Camera authorization and availability errors offer Settings or the library alternative. Overlay-only camera settings are hidden but their stored preferences and custom-camera source remain untouched. Developer acceptance pending: authorization/denial, availability, cancel, repeated retake, no-reference/library/text paths, image orientation, failure retry, save/relaunch, reference snapshots, comparison/share and iPad. The standalone Camera app feature set is not guaranteed by the system picker.

Verification: generic iOS Simulator-target build-for-testing passed without running Simulator; `python3 scripts/test_host.py` passed 93 tests in 19 suites, including existing encoding and Visit Log persistence checks. The system picker, its permissions/dismissal and the new comparison presentation were not exercised on iOS or device.

Historical implementation details below describe the prior custom camera and are retained as verification history, not current UI.

Camera parameter controls implemented: zoom, exposure compensation, flash, tap-to-focus and device-supported manual ISO/shutter, white balance and lens position, with independent camera reset and reference alignment. Host checks passed 93 test functions across 19 suites, including capability/range checks, failed adjustment retry and stale callback handling; generic simulator-target build-for-testing passed without running Simulator. Developer device acceptance remains pending: verify capabilities on different devices, zoom/framing, flash, tap-to-focus versus reference gestures and orientation, manual/auto transitions, exposure and white balance results, reset, interruption/retry, VoiceOver and long-exposure capture. Hardware callbacks, UI layout and actual photo output cannot be established by host tests.

Settings extension implemented: Backup & Restore, Camera, Maps, About & Help. Version-1 JSON exports complete plan/spot/log graphs and photos; confirmed additive restore skips whole existing plan IDs and rolls back only its isolated context on save failure. Camera defaults apply to new sessions and Reset; map style and visited visibility apply to preview/expanded maps without changing lists or progress. About includes version/build, an embedded guide and GitHub issue feedback link with a prefilled template (Rinko-krdk/SeichiTabi). No model schema changes.

Settings verification: `python3 scripts/test_host.py` passed 90 test functions in 19 suites, including parameterized cases. New coverage includes backup graph fields/photos/IDs/status flags, reopening and cascade deletion, duplicate restore, independent-context rollback/retry with unrelated pending edits, malformed/unsupported/duplicate/conflicting data, nonfinite-coordinate rejection, empty archives, camera preference normalization/reset and visible-map filtering with empty/invalid cases. The new test's array-order assumption was corrected; disk NaN normalization exposed by testing now causes explicit rejection rather than a silent coordinate change. Generic iOS Simulator-target `build-for-testing` passed without launching Simulator. No remaining automated failures. UI/file-provider/iOS/device checks remain unexecuted.

Settings developer checklist: export to Files and cancel; restore on an isolated test installation, cancel confirmation, restore twice and inspect added/skipped totals; inspect fields/photos/reference snapshots/visited flags after relaunch, existing-plan skip behavior, invalid-file feedback and deletion. Verify iCloud/local file providers and large-photo archives on device. Check camera defaults and Reset, preference persistence, Standard/Satellite on embedded/expanded/single-spot maps, hiding all visited locations, unchanged lists/progress, GitHub feedback link and prefilled template, version/help text, dark appearance, large text and iPad. Run BackupTests, SpotPhotoTests and PlanMapLayoutTests with the README iOS test command. All interactive checks remain developer-owned.

Implemented: independent saved spot references; rear-camera overlay with 50% default opacity, show/hide, scale/drag, accessible move controls and reset; capture/review/retake; single visit photo from camera or library; reference/work snapshots per record; repeat logging from Ongoing and Add Visit Log in the spot editor for every plan status. Confirmation only updates a draft; explicit record saving persists photo/snapshots and visited together. Cancel preserves the prior draft; failed saves retain inputs and restore only the attempted record/flag.

Record thumbnails open a larger photo view and reference-above-visit comparison with current spot name, recorded work title and record date. CoreGraphics/CoreText rendering preserves aspect ratios and writes a temporary JPEG for system ShareLink; no automatic Photos write. Camera service uses a serial queue and capture IDs; the ViewModel rejects stale results after stop/restart. Background/dismissal stops capture. Denial offers Settings and library/text alternatives; camera and export errors remain retryable.

Verification: `python3 scripts/test_host.py` passed 84 test functions across 18 suites on macOS, including parameterized cases. Coverage includes the pre-camera 42728e9 schema upgrade, existing data retention, reference replacement versus record snapshots, external photo save/reopen and plan/spot deletion, save/deletion failure recovery and retry, repeated logging without duplicate progress, camera denial/retry/stale capture state and encoded comparison dimensions/order. A synthetic comparison JPEG was rendered with the production renderer and visually checked for complete images and upright CJK/date metadata. Generic iOS Simulator-target `build-for-testing` passed, compiling app and test targets without running Simulator. Initial implementation compilation errors and actor/capture warnings were corrected; no remaining automated failures or source compiler warnings. `git diff --check` passed. No iOS runtime, Simulator-dependent tests or device acceptance have been performed for this feature.

Developer checklist: add/cancel/replace/remove references; camera first authorization and Settings denial/re-enable; unavailable camera with library/text fallback; portrait/landscape preview versus saved framing; overlay reset and VoiceOver controls; capture/retake/cancel with an existing photo draft; background/foreground and interruptions; failed-save retry; relaunch with photo/reference retention; replace the live reference and confirm old comparison stays unchanged; revisit without increasing spot progress; plan/spot deletion; compare/export/share cancellation and iPad presentation; large text and dark appearance. Run iOS unit tests with README's command, particularly SpotPhotoTests, VisitLogTests and PersistenceIntegrityTests. Test an in-place iOS store upgrade without resetting data. All remain developer-owned.

## Previous milestone — Pre-VisitLog store upgrade verification

Implemented: extended VisitLogMigrationTests with the historical plan/spot model declarations from Git commit e6ed564, before VisitLog existed. Isolated disk fixtures include pending/completed/empty plans, remote images, visited-without-log data and invalid old coordinates. Direct inferred migration preserves their fields and relationships; tests then correct a coordinate, save notes/photo data, add a visit, edit plan metadata, reopen, delete a plan or spot and reopen again. Surviving plans and spots remain intact. No production schema, data reset or custom migration was introduced.

Verification: `python3 scripts/test_host.py` passed 77 test functions across 18 suites, including both plan/spot deletion variants of the new migration regression. Generic iOS Simulator-target `build-for-testing` passed without launching Simulator. The initial fixture compilation failure caused by a duplicated @Model annotation was corrected; no remaining automated failures. This establishes the e6ed564 → current upgrade on macOS, not every historical schema or iOS upgrades.

Developer checklist: run `VisitLogMigrationTests` using the README's iOS unit-test command (optionally narrow to `-only-testing:SeichiTabiTests/VisitLogMigrationTests`). Where an existing old installation is available, preserve its data and verify an in-place upgrade, plan/spot values, new visits, relaunch and deletion. iOS execution and real-install upgrade remain unverified and developer-owned.

## Previous milestone — Plan metadata editing and reliable saves

Implemented: plan creation and metadata editing with explicit saving and targeted failure recovery. The [behavior specification](../specs/plan-editing.md) now holds field rules, preservation guarantees and acceptance scenarios; the [architecture](ARCHITECTURE.md#manual-planning) describes the data flow. This milestone retains historical verification evidence.

Verification: generic iOS Simulator-target build passed; `python3 scripts/test_host.py` passed 76 test functions across 18 suites on macOS, including the cross-context deletion regression. No remaining automated failures; no Simulator-dependent tests were run. Tests cover disk reopening, three plan states, invalid fields, immediate/later retry, unrelated edits, associated data and deletion. Developer reported this feature accepted with no issues on 2026-11-05. The tested device/runtime and individual checklist results were not specified; this does not establish broader migration or layout coverage.

Regression checklist: see the [specification](../specs/plan-editing.md#开发者回归清单与限制). Feature acceptance was reported by the developer; detailed per-scenario device coverage was not recorded. Documentation baselining does not constitute a new test run.

## Previous milestone — External Apple Maps place links

Implemented: open Apple Maps from Add Spot, copy a place/pin link there and paste it into SeichiTabi. Import coordinates/name/address into editable draft fields, then explicitly save. In-app search and pin selection are removed from the add flow; existing map previews and stored data remain. Links without precise coordinates require manual entry; map viewport centers and routes are not imported.

The Maps button now uses the native maps URL scheme. Optional local photos can be selected, replaced and removed in add/edit forms; SwiftData manages the external binary storage and existing remote images remain as fallback.

Verification: generic iOS Simulator-target build passed; host checks passed 72 test functions across 18 suites, including image encoding, save/retry, photo removal, prior-schema migration and reopen/deletion. Coverage includes modern and legacy place links, short-link expansion, invalid coordinates, external redirects and bounded redirect loops. A public real Apple Maps short link returned HTTP 301 with name/address/coordinate parameters as documented. Simulator/device copy-paste and app switching remain developer-owned and unverified.

Developer checklist: share a named place and a manually dropped pin from Apple Maps; paste/import, edit and save, cancel without writing, and reopen. Test short-link networking failure, missing address/coordinate and route/view-only rejection. Confirm existing plan/spot maps and old data remain available. Verify native Maps opens, choose/cancel/replace/remove a photo (including an iCloud-only photo), cancel the editor, save and relaunch; verify existing photo-less stores upgrade on iOS.

## Previous milestone — Map spot selection

Implemented: search for places using MapKit, choose a result or tap the map to adjust coordinates, and return the selection to the existing spot editor before saving. Manual coordinate input remains available. Manual pins reverse-geocode address candidates for explicit selection, with retry and skip; stale address state is cleared. Search failures and empty results are distinct, and service diagnostics log error identifiers only. Developer logs showed MKErrorDomain code 4 (placemarkNotFound); this is now normalized to an empty result rather than generic lookup failure. Why the tested coordinates return no place remains unconfirmed. Optional spot notes are editable and persisted. Anitabi import entry points are temporarily hidden; previously imported data and source attribution are retained.

Verification: generic iOS Simulator-target build passed. `python3 scripts/test_host.py` passed 62 test functions across 16 suites, including candidate selection/deduplication, stale/cancelled lookups, retry, search failure/empty states, address draft rules, note save/retry, pre-note store migration, log preservation, reopen and deletion. UI interactions, MapKit search results and iOS upgrades are pending developer testing; no Simulator-dependent tests were run.

Developer checklist: search, choose and adjust a place; inspect search error logs in subsystem SeichiTabi/category MapLocation, select/skip an address, retry failed lookups and rapidly move the pin; manually pin a location; cancel and confirm; save/edit a note and relaunch; check empty/error results, dark mode, large text and iPad; verify existing imported spots and logs survive an upgrade. KML import remains planned.

## Previous milestone — Anitabi work search and detail imports

Implemented: Bangumi title search with per-result Anitabi availability checks and retry, ID lookup, work selection and detail endpoint imports. Detail rows without valid coordinates are skipped; count discrepancies are reported. Optional image attribution fields use inferred migration. Host tests cover details, selection, search paging and migration; generic iOS Simulator-target build passes. Live API and iOS migration/UI acceptance remain developer-run. The live endpoint previously returned detail rows without coordinates, so successful import remains unverified.

This import UI is now disabled pending a reliable source of spot coordinates. The prior implementation and data are preserved.

## Previous milestone — Anitabi selective import and cross-work plans

Objective: select Anitabi spots to create a plan or append to an existing plan, skip known sources and permit multiple works per trip. Implementation complete; final automated results and developer acceptance are tracked below.

- Shared ID-based picker supports per-spot selection, select-all-new/clear, invalid/repeated counts and disabled already-present rows. New-plan import uses the user's name/destination/date/notes, filling only empty name/destination fields from the work; manual empty-plan creation remains available.
- Plan detail exposes append import. Optional Anitabi work ID, point ID and work-title snapshots identify sources; save rechecks source keys within the target and batch, returns actual add/skip counts, and preserves metadata/status, user-edited spots and logs. Completed plans remain completed. Same-source spots are independent across plans; different works may be imported into one plan.
- Fresh copies and targeted failure cleanup preserve form/selection and unrelated edits, including immediate retries. Missing/deleted targets fail without creating a replacement. Legacy/manual source-less spots are not guessed or backfilled. Work-title provenance is visible; the legacy stored animeTitle now serves as the plan name. No relationship/delete-rule changes.

Verification: generic iOS Simulator-target app build passed on Xcode 27.0. `python3 scripts/test_host.py` passed 46 test functions across ten suites on macOS, including parameterized cases for completed/ongoing targets and immediate/later retries. Tests cover partial selection, source mapping and batch/target deduplication, per-plan independence, renamed/legacy spots, target deletion (including another context), provenance reopening and additive-source migration followed by import/logging/deletion. The fixture snapshots the preceding committed schema; historical migration fixtures remain intact. No remaining automated failures. No Simulator UI or iOS upgrade checks were run by the agent; these remain developer acceptance work.

Developer acceptance: create from a subset using edited metadata; append another work from pending/ongoing/History plans; verify all-existing/zero-selection states, duplicate hints, cancel, repeated import, rename-then-reimport, save/retry and restart. Check source titles, nil-source legacy warning, large text, dark appearance and iPad. Next: collect these results. Plan metadata editing is implemented in the active milestone; network/API error coverage remains deferred. Links, shared anime entities and external synchronization remain deferred.

## Previous milestone — Local data reliability

Objective: make plan/spot/log ownership explicit and prevent invalid coordinates from entering manual/import saves. Implementation is complete; developer acceptance remains pending.

- Plan deletion cascades to spots and logs; spot deletion cascades only its logs. Home, History and plan detail explicitly save through a focused deletion service, show errors and restore only the targeted graph after failure. Single-log deletion remains deferred.
- New/edit spot forms require valid finite decimal coordinates (latitude ±90, longitude ±180, including boundaries and 0/0). Spot saving explicitly persists, restores failed changes and keeps drafts visible. Existing invalid values are preserved until corrected; regular preview coordinates are valid.
- Imports skip short/non-finite/out-of-range coordinates and show skipped counts. Empty/all-invalid results cannot be saved. Request invalidation prevents stale/cancelled results; save revalidates coordinates and reports failures. Both spot-map modes guard invalid data.

Verification: generic iOS Simulator-target build passed on Xcode 27.0; `python3 scripts/test_host.py` passed 34 test functions across eight suites on macOS (including parameterized cases). Coverage includes disk deletion/reopen without orphan logs, zero/multiple-log graphs, failure restoration plus immediate/later retries, unrelated edits, rated/rating-free migrations and ongoing status retention, coordinate parsing/ranges/persistence, import revalidation and stale/cancelled responses. No remaining automated failures. No Simulator-dependent tests or interactive UI checks were executed; prior milestone results below are historical.

Developer checklist: confirm/cancel plan and spot deletion, restart and verify removed logs; delete the selected ongoing plan and return to Ready; enter negative/zero/boundary/invalid coordinates and correct old values; verify mixed/all-invalid import feedback, save/retry and map unavailable states; inspect large text, dark appearance and iPad. iOS upgrades and older pre-VisitLog stores remain unverified.

## Previous milestone — Ready / Ongoing refinement

Objective: provide a consistent Ready page, resumable plans and an active map. Implementation is complete; developer acceptance checks remain pending below.

Implemented:

- Ready now scrolls and reuses the plan card, a shared progress component and a prominent Start/Resume action. Switch Plan remains secondary; no-plan and no-spot states explain the next step, and empty plans cannot start.
- Plans persist hasStarted (default false) alongside isCompleted; status is pending/ongoing/completed with completion taking precedence. Start/Resume explicitly saves before opening a session. Stop returns to Ready without clearing visit data or moving the plan to History. Multiple plans can remain ongoing; restart returns to Ready and fallback selection prefers ongoing plans by date.
- Completion is a confirmed menu action; plan detail uses the same status-saving service for completion and reopening. Reopening resets to pending and retains spots/logs. Save errors restore only the original flags, preserve the current session and report failure.
- Active Ongoing contains an interactive map plus an expanded view. Shared plan maps filter invalid/non-finite coordinates, show an empty state when needed and distinguish visit status in Ongoing. Visit-only changes do not reset framing.

Verification:

- Generic iOS Simulator-target app build and unit-test build-for-testing passed on Xcode 27.0. Neither launches Simulator. The prior PlanStatus/Equatable actor-isolation warning no longer appears after explicitly making the value enum nonisolated.
- `python3 scripts/test_host.py` passed: 17 test functions across Ongoing, map, migration and existing VisitLog suites on macOS (including the parameterized failure cases). Tests cover transitions, progress/log preservation, independent ongoing plans, invalid starts, completion/history/reopening, failure recovery, disk reopening, deleting a stopped plan without logs and coordinate filtering.
- The migration test opens a snapshot of the pre-hasStarted working schema (with VisitLog) and verifies retained plan IDs/status, spots and visit logs after adding the defaulted field. This passed on macOS; iOS migration and older pre-VisitLog stores remain unverified. At that stage log deletion semantics were deferred; the Local data reliability section above defines cascading ownership.
- No Simulator-dependent tests or interactive UI checks were executed in this work. macOS results are not iOS runtime acceptance.

Pending developer acceptance: Start → Stop → Resume with existing progress; switch between multiple ongoing plans; force-quit/relaunch into Ready; complete to History and reopen to pending; pan/zoom and expand maps, including invalid-coordinate data; confirm dark appearance, large text and iPad layouts. For iOS unit tests, use the developer-run command in README. Pending manual checks do not block further implementation.

Next actions: collect developer test results and address concrete issues, collect deletion/coordinate/record-display acceptance results and verify older pre-VisitLog stores. Camera/photos remain outside this change.

## Supporting workflow — Text and date Visit Logs

Historical milestone. The current flow uses [one-tap check-in](../changes/spot-check-in-simplification.md).

Check-in connects to the selected spot's editor and explicitly saves date and notes with failure recovery, visible error feedback and retry. Cancel paths only dismiss the editor. Save failure restores the original visited flag and removes the new log while preserving existing logs and unrelated pending changes. Saved logs now appear read-only in the existing spot editor; display acceptance and the remaining data-integrity work are pending.

Automated verification covers selection/cancellation state, save/reload and progress, failure/retry with and without prior logs and visited status, and isolated disk-store reopening. It does not exercise the actual Cancel button, swipe dismissal, fresh drafts, error alerts or visual progress updates. Interactive checks remain pending developer testing. Going forward, the developer owns manual Simulator/device checks; agents do not request Simulator access or run Simulator-dependent tests unless explicitly requested (see AGENTS).

Record-display implementation checks: generic iOS Simulator-target build passed on Xcode 27.0, and `python3 scripts/test_host.py` passed all 17 existing test functions across four suites on macOS. These tests verify the existing business baseline, not the new display UI. The spot editor includes read-only date/notes rows sorted by date descending with a UUID tie-breaker, plus empty/missing-field states and isolated preview fixtures. The display-only change made no schema or save-flow changes; rating removal is tracked separately below. No Simulator-dependent tests or interactive previews were run; display acceptance remains pending developer testing.

Remaining work:

Rating removal: removed the persisted VisitLog rating, initializer/save arguments, editor picker and display. Generic iOS Simulator-target build passed; host checks passed 18 test functions across five suites, including rated/unrated legacy-store migration, preserved IDs/date/notes/relationships, subsequent saving and reopening. Only historical test schemas retain rating. Existing ratings are intentionally discarded; no data reset or relationship/delete-rule change was introduced. iOS upgrade and interactive save/display checks remain developer-run. At rating removal, log deletion semantics were still unverified; the Local data reliability section above defines and tests cascading deletion.

1. Developer: manually verify correct spot presentation, Cancel/swipe dismissal, draft reset on reopening, error feedback and visible progress updates. Include small/large text, dark appearance and iPad checks; this is pending acceptance, not a blocker to further implementation.
2. Developer: verify the implemented read-only Visit Logs section from Home and History, including date/UUID ordering, no logs, missing fields, long notes, relaunch, per-spot isolation and a manually visited spot without logs. Richer global history remains deferred.
3. Developer: verify confirmed plan/spot deletion and relaunch on iOS, including the selected ongoing plan. Cascading ownership and host checks are implemented. Single-log deletion remains outside scope. Log saving marks visited, manual visited changes remain available, and visited spots cannot check in again.
4. Verify pre-VisitLog store upgrades without resetting user data. Isolated record-display preview fixtures are implemented; their visual acceptance remains developer-run.

Acceptance: correct spot opens; a log can be saved and viewed after relaunch; failure does not report success; progress updates correctly; deleting a spot/plan has defined tested log behavior; existing stores remain safe. No photos required for this milestone.

The e6ed564 pre-VisitLog upgrade has host regression coverage. Entry/save, record display, deletion and coordinate UI checks remain pending developer acceptance.

## Planned

### Reliable local planning and verification

- Implemented: explicit decimal coordinate fields, shared finite/range validation, visible errors, invalid-import filtering/counts and guarded maps. Developer interaction acceptance remains pending.
- Add business tests for progress, completion, history filtering and API mapping/error handling; make dependencies injectable only where needed for tests.
- Verify legacy-store upgrade with fixtures and decide whether explicit schema versioning is needed. Do not require resetting user data.
- Confirm Ongoing restart/status behavior on iOS using the developer acceptance checks above.
- Confirm intended deployment target and test iPhone/iPad layouts.
- Add a shared scheme and minimal build/test CI when the business test baseline is useful.

Acceptance: meaningful automated tests pass, invalid coordinates cannot be saved, old data is preserved, and the primary local workflow passes a documented simulator/manual smoke check.

### 1.0 acceptance and later work

The previous route acceptance baseline is a single-day itinerary with constraints and visible conflicts or missing estimates. Its proposed spatial replacement is above under Active Development. Plan data and current check-ins must survive relaunch. Verify supported upgrades, a clean-checkout build and the main flows on device.

Later candidates include multi-day planning, independent anime/site organization, user location and nearby detection, location reminders, reusable templates, cloud sync, achievements, social features and Android.

## Known bugs and technical debt

- Existing invalid user coordinates are retained for correction, filtered from maps and rejected on spot save. New/edit/import paths validate coordinates; legacy-data correction UI still needs developer acceptance.
- Spot/log cascade/inverse ownership is explicit and host-tested, including rated/rating-free legacy fixtures. The e6ed564 pre-VisitLog schema has host upgrade/reopen/deletion coverage; iOS upgrades and other historical schemas remain unverified.
- isVisited and logs can disagree by the current manual-visited rule. Ongoing plan status now persists; the currently opened session and selected plan are intentionally temporary.
- Business assertions cover VisitLog, Ongoing, maps, deletion, spot saving, coordinates, import coordination and selected legacy migrations; broader API decoding/error cases and history search still need coverage. UI tests remain launch/screenshot/performance templates. No measured coverage, checked-in shared scheme/test plan or CI baseline.
- Plan map framing is shared and expanded spot maps reuse the guarded preview. Import fetch is injectable and stale responses are ignored; live API/offline image behavior remains unverified.

## Session handoffs

Read this roadmap with Git status/diff and relevant source. Preserve pre-existing changes. For committed implementation history use Git; for enduring design decisions use ARCHITECTURE. Personal session notes are generated for manual Obsidian archiving, never stored as a project journal.
