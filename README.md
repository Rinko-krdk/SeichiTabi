# SeichiTabi

SeichiTabi is an iOS anime pilgrimage planner. Find places connected to a work, decide which stops matter and when they can be visited, and plan a route that fits the day. Check-in dates help track visits during the trip.

In Plan Detail, open **Pilgrimage Planning** to recommend walking groups for up to ten selected stops. Edit, lock or save the arrangement. A configured walking service adds walking distance, estimated duration and route geometry. Use Apple Maps or Google Maps to check connections between groups. [Planning behavior and acceptance](changes/spatial-pilgrimage-planning/tasks.md)

## Current capabilities

**Atlas** opens on the pilgrimage map. A personal Debug build can show a local coordinate sample on first launch. Use **Browse Atlas** to search for works or show saved Atlas favorites. Location cards offer a reference image, Apple Maps navigation and Favorite. Weather currently displays an unavailable state. Visible Debug map markers can display Bangumi work covers. Home, Ongoing, History and Settings remain available in the tab bar. [Prototype configuration and iPhone checklist](changes/map-first-atlas.md)

Create and manage plans and spots, mark favorites and visits, check the map, and revisit completed plans in History. Spot photos can be picked from the photo library, and imported Anitabi spots can show attributed remote images.

Ongoing now has a scrollable Ready page, persistent pending/ongoing/completed plan states, Stop/Resume and confirmed completion. Multiple plans can remain ongoing; reopening the app returns to Ready. The active dashboard includes a map with visit-status markers and an expanded view. Spot entry supports pasted Apple Maps place links and manual decimal coordinates before explicitly saving. Open Apple Maps, select a place or dropped pin, share/copy the link and paste it in Add Spot. Plan and spot maps exclude invalid coordinates. Plan/spot deletion explicitly saves and cascades through visit logs, with visible failure feedback and targeted recovery. UI acceptance remains developer-run.

In Plan Detail, use **+ → Choose from Anitabi** to search for a work and select one spot. If its coordinates are missing, open Anitabi to check the location, then paste an Apple Maps place link or enter coordinates before saving. If Anitabi cannot load the list, retry, open the work map or add the spot manually. See the [rollout and verification notes](docs/ROADMAP.md#release-work-and-verification) for test status. The creation form uses “Plan Name”; the stored field remains animeTitle for compatibility.

See [ROADMAP](docs/ROADMAP.md) for status and acceptance criteria, [ARCHITECTURE](docs/ARCHITECTURE.md) for data flow, and [AGENTS](AGENTS.md) for project instructions. The lightweight [SDD guide](specs/README.md) indexes current behavior specifications; [changes](changes/README.md) explains proposals, implementation and acceptance.

Plan creation and metadata editing are documented in the [behavior specification](specs/plan-editing.md). Earlier verification and acceptance records are linked from the [history index](changes/archive/route-planning-history.md).

The **Settings** tab includes an **Appearance** section with System, Light and Dark options. Changes apply across the app and are saved automatically; System is the default. Interactive appearance and relaunch checks remain developer-run.

Settings also provides **Backup & Restore**, **Maps**, and **About & Help**, in that order. Export a versioned JSON file through Files to retain plans, spots, spot photos and check-in dates. Restore previews counts and asks for confirmation, then adds only plans whose IDs are absent locally; existing plan IDs are skipped in full (no merging or replacement). Preferences are excluded. Invalid files, unsupported versions, duplicate IDs, conflicting record IDs and nonfinite coordinates fail visibly without adding data. Finite legacy out-of-range coordinates are retained for correction. Backups include personal photos and can be large; they are not encrypted by the app.

Map settings select Standard/Satellite and whether visited spots appear on multi-spot maps, including previews and expanded maps. Individual spot maps always show their spot. Lists and progress are unchanged. About & Help shows the bundle version/build, a local user guide and a link to [open a prefilled GitHub issue](https://github.com/Rinko-krdk/SeichiTabi/issues/new). File-provider, appearance and iOS restore acceptance remain developer-run.

## Check-ins and upgrades

In Ongoing, tap **Check In** on an unvisited spot to record the current date and update progress. Open the spot to see its check-in dates. The **Visited** toggle in Edit Spot is independent of the date list.

This upgrade deletes old spot notes, camera references and all old visit records from the app's database, including their dates and photos. Plan notes, ordinary spot photos and visited status are preserved. Restoring a v1 backup also omits the retired data. Backups exported as v2 retain new check-ins. See the [Spot and check-in change](changes/spot-check-in-simplification.md) for rollout and verification.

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

Debug defaults to the public Valhalla demo. Release leaves both walking endpoints empty. To enable walking estimates and route geometry, set `SEICHITABI_VALHALLA_MATRIX_URL` and `SEICHITABI_VALHALLA_ROUTE_URL` in the SeichiTabi target's build settings to the full HTTPS matrix and route URLs of your Valhalla instance. With both values empty, you can still create plans, arrange and save stops, and check in. You can also clear both Debug values to try the app without sending walking requests. [Valhalla demo service guidance](https://valhalla.github.io/valhalla/start/introduction/#public-demo-server)

`scripts/test_host.py` uses Python 3 and Xcode's Swift toolchain. It copies unchanged models, state/save logic and map-layout helpers into a disposable Swift package with no external dependencies, runs the tests and removes the temporary package. Route planning tests use fixed estimates. macOS SwiftData results cover the host runtime. Migration fixtures cover selected historical schemas from the pre-VisitLog schema at `e6ed564` through the schema before optional import-source fields.

For targeted host tests, pass a Swift test filter matching a suite or test name. Repeat `--filter` to select multiple patterns.

```sh
python3 scripts/test_host.py --filter RouteMapLinkTests
python3 scripts/test_host.py --filter RouteMapLinkTests --filter PlanMapLayoutTests
```

The temporary package still compiles its source and test targets before running the selected tests. Omitting `--filter` runs the full host suite. CI skips changes consisting entirely of Markdown files and `LICENSE`; changes including code or workflow files run the build and full host suite.

For developer-run tests, choose an installed simulator name/runtime; this example uses the audit environment:

```sh
xcodebuild -quiet -project SeichiTabi.xcodeproj -scheme SeichiTabi -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=26.5' -derivedDataPath /private/tmp/SeichiTabiDerivedData -only-testing:SeichiTabiTests CODE_SIGNING_ALLOWED=NO test
```

Remove `-only-testing:SeichiTabiTests` to include the UI launch check. Host tests cover saves and retries, plan transitions, check-ins, coordinates/maps, current Anitabi selection, photo encoding/storage, backup round-trips, selected historical migrations, relationship deletion and routing. Network tests inject responses. iOS interaction and migration acceptance remain developer-run.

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

Work search uses [Bangumi](https://bgm.tv/about/copyright). Spot metadata and attributed remote images come from [Anitabi](https://github.com/anitabi/anitabi.cn-document/blob/main/api.md). Map display uses [Apple MapKit](https://developer.apple.com/maps/). Walking estimates and geometry use a configured [Valhalla](https://valhalla.github.io/valhalla/) service. The public Valhalla demo uses [OpenStreetMap data](https://www.openstreetmap.org/copyright). External services and their content are subject to their respective terms and licenses.

For a personal Debug build, copy the local `~/anitabi-index.json` to `SeichiTabi/Resources/atlas-local-index.json` before building. Git ignores this local resource and the Release configuration excludes it. Atlas uses a valid cache first and reads the bundled coordinates directly when needed. Optional Debug artwork adds local work icons and attributed scene images. Markers without a local icon request the work cover from Bangumi. [Local artwork setup](changes/map-first-atlas.md#local-artwork-and-nearby-locations) · [Data permissions](changes/map-first-atlas.md#data-and-permissions).
