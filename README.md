# SeichiTabi

An iOS app for planning anime pilgrimage trips and recording visits. Currently an MVP; the Visit Log workflow is in development.

## Current capabilities

Source includes plan creation/deletion and completion status, spot creation/editing/deletion, favorite/visited flags, plan and spot maps, ongoing dashboards, completed-plan history/search, and imported-spot remote images. These flows still need business-level verification. Visit Log stores date and notes without a rating, and supports entry, cancellation and explicit saving with error feedback and retry. Saved logs are displayed read-only in the spot editor, reached through plan detail from Home or History; display acceptance remains developer-run. See ROADMAP for remaining work and verification limits. Photo library selection, visit photos and comparison export are implemented with developer device acceptance pending; location detection and reusable templates are not implemented.

Ongoing now has a scrollable Ready page, persistent pending/ongoing/completed plan states, Stop/Resume and confirmed completion. Multiple plans can remain ongoing; reopening the app returns to Ready. The active dashboard includes a map with visit-status markers and an expanded view. Spot entry supports pasted Apple Maps place links and manual decimal coordinates before explicitly saving. Open Apple Maps, select a place or dropped pin, share/copy the link and paste it in Add Spot. Plan and spot maps exclude invalid coordinates. Plan/spot deletion explicitly saves and cascades through visit logs, with visible failure feedback and targeted recovery. UI acceptance remains developer-run.

Apple Maps link import and optional notes are implemented; copy/paste and app switching remain developer-run. In-app map search/pin entry is no longer exposed; existing map previews remain. Anitabi import is temporarily unavailable in the UI because live responses have omitted spot coordinates. Existing imported spots, images, source metadata and visit logs remain available. The creation form uses “Plan Name”; the stored field remains animeTitle for compatibility.

See [ROADMAP](docs/ROADMAP.md) for status and acceptance criteria, [ARCHITECTURE](docs/ARCHITECTURE.md) for data flow, and [AGENTS](AGENTS.md) for project instructions. The lightweight [SDD guide](specs/README.md) indexes current behavior specifications; [changes](changes/README.md) explains proposals, implementation and acceptance.

Plan creation and metadata editing are documented in the [behavior specification](specs/plan-editing.md). The [roadmap milestone](docs/ROADMAP.md#previous-milestone--plan-metadata-editing-and-reliable-saves) retains historical verification and developer acceptance limits.

The **Settings** tab includes an **Appearance** section with System, Light and Dark options. Changes apply across the app and are saved automatically; System is the default. Interactive appearance and relaunch checks remain developer-run.

Settings also provides **Backup & Restore**, **Maps**, and **About & Help**, in that order. Export a versioned JSON file through Files to retain plans, spots, visit logs, images and reference snapshots. Restore previews counts and asks for confirmation, then adds only plans whose IDs are absent locally; existing plan IDs are skipped in full (no merging or replacement). Preferences are excluded. Invalid files, unsupported versions, duplicate IDs, conflicting record IDs and nonfinite coordinates fail visibly without adding data. Finite legacy out-of-range coordinates are retained for correction. Backups include personal photos and can be large; they are not encrypted by the app.

Map settings select Standard/Satellite and whether visited spots appear on multi-spot maps, including previews and expanded maps. Individual spot maps always show their spot. Lists and progress are unchanged. About & Help shows the bundle version/build, a local user guide and a GitHub issue link with a prefilled feedback template for Rinko-krdk/SeichiTabi. File-provider, share-sheet, camera, appearance and iOS restore acceptance remain developer-run.

## Camera and comparison

Save a Camera Reference in the spot editor, then open Add Visit Log or check in from Ongoing. View the reference, open the iPhone Camera manually from Control Center or the Home Screen, take a photo, then return and choose it from the photo library. Compare the images in the editor and save the record explicitly. The app does not automatically open Camera or receive the photo. The AVFoundation camera implementation and its preferences remain in source but have no user entry point. Device acceptance is pending.

Tap a saved record's photo for a larger view. With a reference snapshot, choose **Comparison** or **Create Comparison**, then **Share Comparison**. Export places the reference above the clean real photo, keeps both complete, and includes the current spot name, record date and recorded work title when present. Sharing uses a temporary JPEG; the app does not automatically save to Photos. Photo selection, returning from Camera and share-sheet acceptance remain pending (see ROADMAP).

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
