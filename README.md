# SeichiTabi

SeichiTabi is a personal, native iOS app for exploring anime pilgrimage locations. Browse works, save places, organize guides and record visits. It is not distributed through the App Store.

## Current capabilities

**Atlas** opens on the pilgrimage map. A personal Debug build can show a local coordinate sample on first launch and seed the shared device cache. Use the **Search Work** field to find a work and show only its spots; recent work searches are kept locally, and **Anime** remains the full work browser. Location cards offer a reference image, Apple Maps navigation, Favorite and an entry to personal place details. Weather currently displays an unavailable state. Visible Debug map markers can display Bangumi work covers. [Prototype configuration and iPhone checklist](changes/map-first-atlas.md)

**Anime** presents the same Atlas catalogue as a work browser. Search by title, open a work to see its place count and locations, or show the work on the Atlas map. Covers use the existing Atlas artwork pipeline.

**Collection** brings Favorites, Visited, My Guides, All Places and Custom Places together. A guide is a name, an optional note, an ordered place list and a map. Saved places are independent: the same place can be in several guides, and removing it from a guide does not delete its favorite, photo, notes or visits. Add places from Atlas/Anime, manually, or from an Apple Maps link. Places keep one local photo, an optional note, favorite state and visit history. Atlas favorites are imported once into the same saved-place library. There is no separate start, stop or completion flow.

Adding a place to a guide does not automatically favorite it. Deleting a guide removes only the guide and its connections; places and visits remain in Collection. Deleting a saved place removes its photo, guide connections and visit logs after confirmation. Guide and place maps exclude invalid coordinates. UI acceptance remains developer-run.

See [ROADMAP](docs/ROADMAP.md) for status and acceptance criteria, [ARCHITECTURE](docs/ARCHITECTURE.md) for data flow, and [AGENTS](AGENTS.md) for project instructions. The lightweight [SDD guide](specs/README.md) indexes current behavior specifications; [changes](changes/README.md) explains proposals, implementation and acceptance.

Guide creation and metadata editing are documented in the [behavior specification](specs/plan-editing.md).

The **Settings** tab includes an **Appearance** section with System, Light and Dark options. Changes apply across the app and are saved automatically; System is the default. Interactive appearance and relaunch checks remain developer-run.

Settings also provides **Backup & Restore**, **Maps**, and **About & Help**, in that order. Export a JSON file through Files to retain guides, saved places, guide order, notes, favorites, photos and visit dates. Restore validates the complete archive before writing; existing guides are skipped, while places and visits are merged by identity. Preferences are excluded. Invalid files, unsupported formats, duplicate IDs, conflicting references and nonfinite coordinates fail visibly without adding data. Old v1–v3 plan backups are not supported. Backups include personal photos and can be large; they are not encrypted by the app.

Map settings select Standard/Satellite and whether visited places appear on multi-place maps, including previews and expanded maps. Individual place maps always show their place. About & Help shows the bundle version/build, a local user guide and a link to [open a prefilled GitHub issue](https://github.com/Rinko-krdk/SeichiTabi/issues/new). File-provider, appearance and iOS restore acceptance remain developer-run.

## Visits and data migration

Open a place or an Atlas spot and choose Check In. The app requests one foreground location and accepts a check-in only within 100 m with a recent, accurate position. The time is recorded automatically; the same place accepts at most one new check-in per local calendar day. Visit History remains available, and the Visited badge means any historical visit. Existing visits are retained and can be deleted individually. [Check-in behavior and iPhone acceptance](changes/location-verified-check-in.md)

The library uses a new SwiftData store. The previous store is left untouched. The app makes a verified snapshot under `LegacyStoreBackup/snapshot-…` before opening the new library, and retries with a fresh snapshot after an interrupted copy. Existing guide/place/photo/visit data is not migrated automatically. Atlas favorites are imported once from UserDefaults and remain idempotent. Keep the old store and an exported backup until the new library has been checked.

## Environment

- Project and shared scheme are `SeichiTabi.xcodeproj` and `SeichiTabi`.
- The deployment target is iOS 26.2 for iPhone and iPad.
- Swift language mode: 5, with approachable concurrency and default MainActor isolation enabled.
- Local verification uses Xcode 27.0 and Python 3. [GitHub Actions](.github/workflows/ci.yml) selects Xcode 26.6 on the `macos-26` runner.
- The project uses Apple frameworks and has no external Swift package dependencies.

For first-time setup, clone the repository. The build and host-test commands below are also used by CI.

```sh
git clone https://github.com/Rinko-krdk/SeichiTabi.git
cd SeichiTabi
xcodebuild -quiet -project SeichiTabi.xcodeproj -scheme SeichiTabi \
  -configuration Debug -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath /private/tmp/SeichiTabiDerivedData CODE_SIGNING_ALLOWED=NO build-for-testing
python3 scripts/test_host.py
```

To run the app, open the project in Xcode and select an installed simulator. For a physical device, select your own Team and a unique bundle identifier in the app target's Signing & Capabilities settings.

For agent-assisted development, choose checks using the [validation levels](AGENTS.md#risk-based-validation). The developer owns manual Simulator/device testing. Run Simulator-dependent tests only when explicitly requested. The generic simulator-target build above compiles without running the app.

`scripts/test_host.py` uses Python 3 and Xcode's Swift toolchain. It copies unchanged models, state/save logic and map-layout helpers into a disposable Swift package with no external dependencies, runs the tests and removes the temporary package. macOS SwiftData results cover the host runtime. The suite covers place identity, multi-guide relationships, deletion semantics, visit derivation, backup round-trips and Atlas favorite import.

For targeted host tests, pass a Swift test filter matching a suite or test name. Repeat `--filter` to select multiple patterns.

```sh
python3 scripts/test_host.py --filter PlaceMapLayoutTests
python3 scripts/test_host.py --filter PlaceMapLayoutTests --filter CoordinateImportTests
```

The temporary package still compiles its source and test targets before running the selected tests. Omitting `--filter` runs the full host suite. CI skips changes consisting entirely of Markdown files and `LICENSE`; changes including code or workflow files run the build and full host suite.

For developer-run tests, choose an installed simulator name/runtime; this example uses the audit environment:

```sh
xcodebuild -quiet -project SeichiTabi.xcodeproj -scheme SeichiTabi -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=26.5' -derivedDataPath /private/tmp/SeichiTabiDerivedData -only-testing:SeichiTabiTests CODE_SIGNING_ALLOWED=NO test
```

Remove `-only-testing:SeichiTabiTests` to include the UI launch check. Host tests cover place identity, guide relationships, deletion, visit derivation, coordinates/maps, photo encoding/storage and backup round-trips. Network tests inject responses. iOS interaction and migration acceptance remain developer-run.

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
  RemoteModels/ Components/ Utilities/ PreviewContent/
SeichiTabiTests/
SeichiTabiUITests/
SeichiTabi.xcodeproj/
scripts/test_host.py
```

## Development sessions

Use `$daily-starter` when you need to recover context and select a task, and `$wrap-up` when you want a session summary. Wrap-up reuses valid verification evidence and runs checks still needed for the risk. Request an archive note explicitly when a copyable Obsidian note is needed. These personal Skills live outside the repository in `~/.agents/skills/`; collaborators install their own copies. Neither commits or pushes automatically. Update project documents only when facts or meaningful task status change; do not store routine session journals here.

## License and data sources

The repository's original code, documentation and light and dark app icons are available under the [MIT License](LICENSE).

Work covers use [Bangumi](https://bgm.tv/about/copyright). Place metadata and attributed remote images come from [Anitabi](https://github.com/anitabi/anitabi.cn-document/blob/main/api.md). Map display uses [Apple MapKit](https://developer.apple.com/maps/). External services and their content are subject to their respective terms and licenses.

For a personal Debug build, copy the local `~/anitabi-index.json` to `SeichiTabi/Resources/atlas-local-index.json` before building. Git ignores this local resource and the Release configuration excludes it. Atlas uses a valid cache first; a valid bundled sample repairs or seeds the cache shared by build configurations. A personal Release build installed over that Debug build can read the retained cache, but a fresh Release installation has no bundled catalogue or enabled static downloader. Release also does not automatically fetch saved reference image URLs. iOS may clear files in Caches, so keep a Debug installation path for recovery. Optional Debug artwork adds local work icons and attributed scene images. Markers without a local icon request the work cover from Bangumi. [Local artwork setup](changes/map-first-atlas.md#local-artwork-and-nearby-locations) · [Data permissions](changes/map-first-atlas.md#data-and-permissions).
