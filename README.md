# SeichiTabi

An iOS app for planning anime pilgrimage trips and recording visits. Currently an MVP; the Visit Log workflow is in development.

## Current capabilities

Source includes plan creation/deletion and completion status, spot creation/editing/deletion, favorite/visited flags, plan and spot maps, ongoing dashboards, completed-plan history/search, and imported-spot remote images. These flows still need business-level verification. Visit Log stores date and notes without a rating, and supports entry, cancellation and explicit saving with error feedback and retry. Saved logs are displayed read-only in the spot editor, reached through plan detail from Home or History; display acceptance remains developer-run. See ROADMAP for remaining work and verification limits. Same-scene camera capture, visit photos and comparison export are implemented with developer device acceptance pending; location detection and reusable templates are not implemented.

Ongoing now has a scrollable Ready page, persistent pending/ongoing/completed plan states, Stop/Resume and confirmed completion. Multiple plans can remain ongoing; reopening the app returns to Ready. The active dashboard includes a map with visit-status markers and an expanded view. Spot entry supports pasted Apple Maps place links and manual decimal coordinates before explicitly saving. Open Apple Maps, select a place or dropped pin, share/copy the link and paste it in Add Spot. Plan and spot maps exclude invalid coordinates. Plan/spot deletion explicitly saves and cascades through visit logs, with visible failure feedback and targeted recovery. UI acceptance remains developer-run.

Apple Maps link import and optional notes are implemented; copy/paste and app switching remain developer-run. In-app map search/pin entry is no longer exposed; existing map previews remain. Anitabi import is temporarily unavailable in the UI because live responses have omitted spot coordinates. Existing imported spots, images, source metadata and visit logs remain available. The creation form uses “Plan Name”; the stored field remains animeTitle for compatibility.

See [ROADMAP](docs/ROADMAP.md) for status and acceptance criteria, [ARCHITECTURE](docs/ARCHITECTURE.md) for data flow, and [AGENTS](AGENTS.md) for project instructions.

Plan creation explicitly saves before dismissing. Plan Detail shows the trip date and an Edit Plan sheet for name, destination, date and notes in every plan status. Forms keep temporary drafts; cancellation does not write, and save failures preserve inputs for retry. Editing retains status, spots and visit logs. The developer reported this feature accepted with no issues on 2026-11-05; detailed device/layout coverage was not specified.

## Same-scene camera

Save a separate **Camera Reference** in Add/Edit Spot, then open **Add Visit Log** in the spot editor or check in from Ongoing. Already-visited spots can add another record without increasing progress. Choose **Take Photo**, align the reference using opacity/scale/drag (or move buttons), capture and confirm; only saving the record persists the photo and marks visited. Camera cancel keeps the prior draft. A library photo or text-only record is also supported. Saved reference edits are used for new records; existing records retain their reference/work snapshot.

Tap a saved record's photo for a larger view. With a reference snapshot, choose **Comparison** or **Create Comparison**, then **Share Comparison**. Export places the reference above the clean real photo, keeps both complete, and includes the current spot name, record date and recorded work title when present. Sharing uses a temporary JPEG; the app does not automatically save to Photos. Permission denial offers Settings; unavailable/interrupted cameras show retry feedback. Real-device orientation/framing, permission and share-sheet acceptance remain pending (see ROADMAP).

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

Run business checks on macOS without Simulator:

```sh
python3 scripts/test_host.py
```

The script uses Python 3 and Xcode's Swift toolchain. It copies unchanged models, state/save logic and map-layout helpers into a disposable Swift package with no external dependencies, runs the VisitLog/Ongoing/map/import/persistence/migration tests and removes the temporary package. macOS SwiftData results do not establish iOS runtime or UI behavior. Migration fixtures represent the pre-VisitLog plan/spot schema from Git commit `e6ed564`, the pre-hasStarted schema with VisitLog, the subsequent rated schema, the rating-free schema before explicit log relationships and the schema before optional import-source fields; they do not represent every historical store version.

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
