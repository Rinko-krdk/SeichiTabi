# SeichiTabi

SeichiTabi is an iOS anime pilgrimage planner. Find places connected to a work, decide which stops matter and when they can be visited, and plan a route that fits the day. Check-in dates help track visits during the trip.

To plan a single day on foot, open **Plan Route** in Plan Detail, set the trip times and endpoints, and include up to five candidate stops. Tap **Generate Route** to see an estimated itinerary with Valhalla walking times, visit windows, and any optional stops left out. Use **Edit Constraints** to revise the draft and generate again. Start, finish, departure and latest arrival are saved with each plan. Stop constraints, the selected time zone and the itinerary last until you leave route planning. See the [interaction specification](changes/route-planning-interaction.md) and [roadmap](docs/ROADMAP.md#active-development--single-day-route-planning) for acceptance criteria and test status.

Plan Detail also offers **Preview Pilgrimage Planning** for spatial walking groups, manual edits, locks, saved arrangements, and map handoff between groups. It supports up to ten candidate stops per recommendation during device acceptance. See the [spatial behavior and acceptance checklist](changes/spatial-pilgrimage-planning/tasks.md).

## Current capabilities

Create and manage plans and spots, mark favorites and visits, check the map, and revisit completed plans in History. Spot photos can be picked from the photo library, and imported Anitabi spots can show attributed remote images.

Ongoing now has a scrollable Ready page, persistent pending/ongoing/completed plan states, Stop/Resume and confirmed completion. Multiple plans can remain ongoing; reopening the app returns to Ready. The active dashboard includes a map with visit-status markers and an expanded view. Spot entry supports pasted Apple Maps place links and manual decimal coordinates before explicitly saving. Open Apple Maps, select a place or dropped pin, share/copy the link and paste it in Add Spot. Plan and spot maps exclude invalid coordinates. Plan/spot deletion explicitly saves and cascades through visit logs, with visible failure feedback and targeted recovery. UI acceptance remains developer-run.

In Plan Detail, use **+ → Choose from Anitabi** to search for a work and select one spot. If its coordinates are missing, open Anitabi to check the location, then paste an Apple Maps place link or enter coordinates before saving. If Anitabi cannot load the list, retry, open the work map or add the spot manually. See the [rollout and verification notes](docs/ROADMAP.md#implemented-but-requiring-verification) for test status. The creation form uses “Plan Name”; the stored field remains animeTitle for compatibility.

See [ROADMAP](docs/ROADMAP.md) for status and acceptance criteria, [ARCHITECTURE](docs/ARCHITECTURE.md) for data flow, and [AGENTS](AGENTS.md) for project instructions. The lightweight [SDD guide](specs/README.md) indexes current behavior specifications; [changes](changes/README.md) explains proposals, implementation and acceptance.

Plan creation and metadata editing are documented in the [behavior specification](specs/plan-editing.md). The [roadmap milestone](docs/ROADMAP.md#previous-milestone--plan-metadata-editing-and-reliable-saves) retains historical verification and developer acceptance limits.

The **Settings** tab includes an **Appearance** section with System, Light and Dark options. Changes apply across the app and are saved automatically; System is the default. Interactive appearance and relaunch checks remain developer-run.

Settings also provides **Backup & Restore**, **Maps**, and **About & Help**, in that order. Export a versioned JSON file through Files to retain plans, spots, spot photos and check-in dates. Restore previews counts and asks for confirmation, then adds only plans whose IDs are absent locally; existing plan IDs are skipped in full (no merging or replacement). Preferences are excluded. Invalid files, unsupported versions, duplicate IDs, conflicting record IDs and nonfinite coordinates fail visibly without adding data. Finite legacy out-of-range coordinates are retained for correction. Backups include personal photos and can be large; they are not encrypted by the app.

Map settings select Standard/Satellite and whether visited spots appear on multi-spot maps, including previews and expanded maps. Individual spot maps always show their spot. Lists and progress are unchanged. About & Help shows the bundle version/build, a local user guide and a GitHub issue link with a prefilled feedback template for Rinko-krdk/SeichiTabi. File-provider, appearance and iOS restore acceptance remain developer-run.

## Check-ins and upgrades

In Ongoing, tap **Check In** on an unvisited spot to record the current date and update progress. Open the spot to see its check-in dates. The **Visited** toggle in Edit Spot is independent of the date list.

This upgrade deletes old spot notes, camera references and all old visit records from the app's database, including their dates and photos. Plan notes, ordinary spot photos and visited status are preserved. Restoring a v1 backup also omits the retired data. Backups exported as v2 retain new check-ins. See the [Spot and check-in change](changes/spot-check-in-simplification.md) for rollout and verification.

## Environment

- Xcode project: `SeichiTabi.xcodeproj`; scheme: `SeichiTabi`.
- Current deployment target: iOS 26.2; iPhone and iPad.
- Swift language mode: 5, with approachable concurrency and default MainActor isolation enabled.
- Audit environment: Xcode 27.0; Debug simulator build passed. This is a tested environment, not an established minimum Xcode version.
- Apple frameworks only; no package dependencies declared in the project.

Open the project in Xcode and select a simulator. Device builds require your own signing setup. Run the following commands from this repository root:

```sh
xcodebuild -quiet -project SeichiTabi.xcodeproj -scheme SeichiTabi -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' -derivedDataPath /private/tmp/SeichiTabiDerivedData CODE_SIGNING_ALLOWED=NO build
xcrun simctl list devices available
```

For agent-assisted development, the developer owns manual Simulator/device testing. Agents run available builds and checks without Simulator access, and leave Simulator-dependent tests unexecuted unless explicitly requested. The generic simulator-target build above compiles without running the app. See AGENTS for the project-specific feature-development rule.

The Debug build uses the public Valhalla demo at `https://valhalla1.openstreetmap.de/sources_to_targets`. To enable walking estimates in Release, set `SEICHITABI_VALHALLA_MATRIX_URL` in the SeichiTabi target’s Release build settings to the full HTTPS matrix URL of your Valhalla instance. [Valhalla demo service guidance](https://valhalla.github.io/valhalla/start/introduction/#public-demo-server)

The spatial preview also uses `SEICHITABI_VALHALLA_ROUTE_URL` for route geometry. Debug uses the demo route endpoint. Release requires separately configured HTTPS matrix and route endpoints for the two capabilities.

Run business checks on macOS without Simulator:

```sh
python3 scripts/test_host.py
```

The script uses Python 3 and Xcode's Swift toolchain. It copies unchanged models, state/save logic and map-layout helpers into a disposable Swift package with no external dependencies, runs the tests and removes the temporary package. Route planning tests use fixed estimates. macOS SwiftData results do not establish iOS runtime or UI behavior. Migration fixtures represent the pre-VisitLog plan/spot schema from Git commit `e6ed564`, the pre-hasStarted schema with VisitLog, the subsequent rated schema, the rating-free schema before explicit log relationships and the schema before optional import-source fields; they do not represent every historical store version.

For developer-run tests, choose an installed simulator name/runtime; this example uses the audit environment:

```sh
xcodebuild -quiet -project SeichiTabi.xcodeproj -scheme SeichiTabi -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=26.5' -derivedDataPath /private/tmp/SeichiTabiDerivedData -only-testing:SeichiTabiTests CODE_SIGNING_ALLOWED=NO test
```

Remove `-only-testing:SeichiTabiTests` to include UI tests. Business tests cover VisitLog saving/retry, Ongoing transitions and selection, store reopening, rated/unrated schema migration, graph deletion and failure recovery, spot saves, coordinate parsing/ranges, import mapping, selection, per-plan source deduplication, cross-work creation/append, failed-save retries, source migration and stale/cancelled responses. Import tests inject responses without calling the live API. The original unit example remains empty, and UI tests cover launch/screenshot/performance only. No business coverage percentage has been measured. PlanStatus is explicitly nonisolated; the prior status/Equatable warning no longer appears in the current build.

## Structure

```text
AGENTS.md
docs/ARCHITECTURE.md
docs/ROADMAP.md
specs/README.md
specs/plan-editing.md
changes/README.md
SeichiTabi/
  App/ Models/ Views/ ViewModels/ Services/
  Repositories/ RemoteModels/ Components/ Utilities/ PreviewContent/
SeichiTabiTests/
SeichiTabiUITests/
SeichiTabi.xcodeproj/
scripts/test_host.py
```

## Development sessions

Use `$daily-starter` to recover context and select a task, and `$wrap-up` to verify work and summarize remaining tasks. Request an archive note explicitly when a copyable Obsidian note is needed. These personal Skills live outside the repository in `~/.agents/skills/`; collaborators install their own copies. Neither commits or pushes automatically. Update project documents only when facts or meaningful task status change; do not store routine session journals here.
