# SeichiTabi

An iOS app for planning anime pilgrimage trips and recording visits. Currently an MVP; the Visit Log workflow is in development.

## Current capabilities

Source includes plan creation/deletion and completion status, spot creation/editing/deletion, favorite/visited flags, plan and spot maps, ongoing dashboards, completed-plan history/search, and Anitabi import with remote images. These flows still need business-level verification. Committed check-in marks a spot as visited directly. The Visit Log model and editor are unfinished local work, excluded from this documentation commit; see ROADMAP for the remaining work. Camera, location detection and reusable templates are not implemented.

See [ROADMAP](docs/ROADMAP.md) for status and acceptance criteria, [ARCHITECTURE](docs/ARCHITECTURE.md) for data flow, and [AGENTS](AGENTS.md) for project instructions.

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

Choose an installed simulator name/runtime for tests; this example uses the audit environment:

```sh
xcodebuild -quiet -project SeichiTabi.xcodeproj -scheme SeichiTabi -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=26.5' -derivedDataPath /private/tmp/SeichiTabiDerivedData -only-testing:SeichiTabiTests CODE_SIGNING_ALLOWED=NO test
```

Remove `-only-testing:SeichiTabiTests` to include UI tests. Existing tests are templates: the unit example has no assertions, and UI tests cover launch/screenshot/performance only. No business coverage percentage has been measured. The audit detected an actor-isolation warning in `PilgrimagePlan.status`; see ROADMAP.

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
```

## Development sessions

Use `$daily-starter` to recover context and select a task, and `$wrap-up` to verify work and summarize remaining tasks. Request an archive note explicitly when a copyable Obsidian note is needed. These personal Skills live outside the repository in `~/.agents/skills/`; collaborators install their own copies. Neither commits or pushes automatically. Update project documents only when facts or meaningful task status change; do not store routine session journals here.
