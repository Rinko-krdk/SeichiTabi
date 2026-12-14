# SeichiTabi 1.0

SeichiTabi is a personal iPhone and iPad app for exploring anime locations, organizing pilgrimage guides and recording visits. A fresh Release installation has no Atlas catalogue. See [Debug data setup](#license-and-data-sources) before running the map.

## Current capabilities

- **Atlas** opens on a map. Search for a work to frame all its spots. Zoom from dots to scene previews, then open a spot for attribution, Apple Maps, Favorite, Add to Guide or Check In.
- **Anime** searches original and localized titles. Browse favorites, open a work’s spot list or show it on Atlas. The list and filtered map share scene thumbnails.
- **Collection** groups favorites, visited places, guides, all places and custom places. Add a place manually or from an Apple Maps link. Reorder guide entries and open walking directions between consecutive places in Apple Maps or Google Maps. Removing a guide or entry keeps the underlying place and visits. Deleting a place removes its guide links, photo and visits.
- **Compare Photos** opens from Atlas and place details. Adjust the personal photo, swap the stack, toggle the capture footer and save a full-resolution PNG to Photos. Session edits leave the saved photo intact.
- **Settings** controls appearance, map style and visited-place visibility on multi-place maps. About & Help includes the build number, user guide and issue link.

## Library and backups

Export and restore JSON through Files in Settings. Backups contain guides, order, places, notes, favorites, photos and visits. They exclude preferences and the Atlas catalogue. Keep these unencrypted files private. Restore validates the archive, skips existing guide IDs and merges places and visits by identity. The current format is `SeichiTabiLibrary` version 1. Earlier plan backups (v1–v3) are incompatible.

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
git clone https://github.com/VincentLTY-147/SeichiTabi.git
cd SeichiTabi
xcodebuild -quiet -project SeichiTabi.xcodeproj -scheme SeichiTabi \
  -configuration Debug -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath /private/tmp/SeichiTabiDerivedData CODE_SIGNING_ALLOWED=NO build-for-testing
python3 scripts/test_host.py
```

For an unsigned Release compilation targeting iOS devices, run

```sh
xcodebuild -quiet -project SeichiTabi.xcodeproj -scheme SeichiTabi \
  -configuration Release -destination 'generic/platform=iOS' \
  -derivedDataPath /private/tmp/SeichiTabiRelease CODE_SIGNING_ALLOWED=NO build
```

To run the app, open the project in Xcode and select an installed simulator. For a physical device, select your own Team and a unique bundle identifier in the app target's Signing & Capabilities settings.

For agent-assisted development, choose checks using the [validation levels](AGENTS.md#risk-based-validation). The developer owns manual Simulator/device testing. Run Simulator-dependent tests only when explicitly requested. The generic simulator-target build above compiles without running the app.

`scripts/test_host.py` uses Python 3 and Xcode's Swift toolchain. It copies unchanged models, state/save logic and map-layout helpers into a disposable Swift package with no external dependencies, runs the tests and removes the temporary package. macOS SwiftData results cover the host runtime. Set `SEICHITABI_ATLAS_LOCAL_SAMPLES=1` to include the optional local catalogue test when both `~/anitabi-index.json` and `~/anitabi-detail-sample.json` match the [reference dataset](changes/map-first-atlas.md#sample-evidence).

For targeted host tests, pass a Swift test filter matching a suite or test name. Repeat `--filter` to select multiple patterns.

```sh
python3 scripts/test_host.py --filter PlaceMapLayoutTests
python3 scripts/test_host.py --filter PlaceMapLayoutTests --filter CoordinateImportTests
```

The temporary package still compiles its source and test targets before running the selected tests. Omitting `--filter` runs the full host suite. CI skips changes consisting entirely of Markdown files and `LICENSE`; changes including code or workflow files run the build and full host suite.

For developer-run iOS tests, substitute an installed simulator name and runtime in this example.

```sh
xcodebuild -quiet -project SeichiTabi.xcodeproj -scheme SeichiTabi -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=26.5' -derivedDataPath /private/tmp/SeichiTabiDerivedData -only-testing:SeichiTabiTests CODE_SIGNING_ALLOWED=NO test
```

Remove `-only-testing:SeichiTabiTests` to include the UI launch check. Host tests cover place identity, guide relationships, deletion, visit derivation, coordinates/maps, photo encoding/storage and backup round-trips. Network tests inject responses. iOS interaction and migration acceptance remain developer-run.

## Project guide

- [Architecture](docs/ARCHITECTURE.md) covers the SwiftUI, SwiftData and MapKit flows. Start at `SeichiTabi/App/SeichiTabiApp.swift` and `Views/Root/ContentView.swift`.
- [Roadmap](docs/ROADMAP.md) tracks remaining device checks. [Data and distribution](docs/OPEN_SOURCE_READINESS.md) covers service access, privacy and attribution.
- [Agent instructions](AGENTS.md), [behavior specs](specs/README.md) and [change workflow](changes/README.md) describe development and acceptance.

## License and data sources

The repository's original code, documentation and light and dark app icons are available under the [MIT License](LICENSE).

Work covers use [Bangumi](https://bgm.tv/about/copyright). Place metadata and attributed remote images come from [Anitabi](https://github.com/anitabi/anitabi.cn-document/blob/main/api.md). Map display uses [Apple MapKit](https://developer.apple.com/maps/). External services and their content are subject to their respective terms and licenses.

For personal Debug use, copy a permitted `~/anitabi-index.json` to `SeichiTabi/Resources/atlas-local-index.json`. A valid local sample seeds or repairs the device cache. A Release install over Debug can read that cache, but iOS may purge it. Release excludes the sample, local artwork and automatic catalogue and screenshot downloads. [Atlas configuration and permissions](changes/map-first-atlas.md) covers optional artwork, authorized downloads and device checks.
