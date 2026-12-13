# SeichiTabi 1.0 roadmap

This file tracks current release work and verification gaps. Expected behavior lives in [specs](../specs/README.md) and approved [changes](../changes/README.md). Source and tests establish implementation evidence.

## Current product

The primary flow is find places → arrange walking groups → review and adjust → check in.

- Create and edit plans and spots, including local photos, favorites and visited status.
- Add spots manually, from Apple Maps place links or through Anitabi single-spot selection.
- Recommend walking groups for up to ten selected stops, edit and lock groups, save arrangements and open external maps for connections.
- Start, stop and resume plans, record check-in dates, complete plans and reopen them from History.
- Export and restore JSON backups, choose appearance and map preferences.

The developer accepted the spatial planner's iPhone entry switch. Production matrix and route endpoints, attribution, capacity and the public recommendation limit still need confirmation. Release endpoint values are empty. [Planning acceptance](../changes/spatial-pilgrimage-planning/tasks.md)

## Atlas prototype

Atlas can show a bundled local coordinate sample on first launch in a personal Debug build. Debug can display Bangumi covers for visible locations and refresh coordinates through authorized cache-first downloads. Live endpoint and screenshot checks remain pending permission confirmation. The prototype provides local work and series search, viewport-based marker limits and source-attributed spot details. The developer’s iPhone interaction and performance checks are pending. [Prototype acceptance](../changes/map-first-atlas.md)

The redesigned place card includes a 16:9 hero, Apple Maps navigation, independent Atlas favorites and a weather placeholder. iPhone presentation and action acceptance remain pending. [Place card checks](../changes/atlas-place-card.md)

## Release work and verification

- Editor autosave, one-tap check-in and Anitabi single-spot selection are implemented. Their remaining interaction acceptance stays recorded in the corresponding change. [Autosave](../changes/editor-autosave.md) · [Check-in](../changes/spot-check-in-simplification.md) · [Anitabi](../changes/anitabi-spot-selection.md)
- Developer checks remain for Files export/restore, iOS old-store upgrades, deletion/retry, appearance retention, large text and iPad layouts. Host migration fixtures cover selected historical schemas, including the pre-VisitLog store, without resetting data.
- The shared scheme compiles app, unit and UI test targets. CI is configured for generic iOS compilation and macOS host tests. Hosted verification remains pending.
- MIT covers original code, documentation and the existing app icons, as confirmed by the developer. External content and services retain their own terms.
- Pre-release cleanup removes the hidden camera/comparison, in-app location picker and batch-import chains. Simple sheet/search state lives in its View. Ordinary photos, current imports, storage compatibility and the spatial algorithm remain supported.

## Regression checks

Use the [README commands](../README.md#environment) for host tests and generic iOS compilation. Use the [spatial benchmark](../changes/spatial-pilgrimage-planning/benchmark-results.md) when changing algorithm behavior. UI testing is developer-run.

Cleanup verification on Xcode 27.0 passed 85 host tests across 22 suites and generic iOS build-for-testing. All 180 spatial benchmark configurations matched the checked-in results excluding timing. Simulator/device checks were not run.

The host suite covers saves and failure recovery, plan transitions, check-in, coordinates/maps, current import selection, photos, backup, relationships/deletion, selected migrations and routing. The UI target retains a launch check. Coverage percentage is unmeasured.

## Compatibility and known limits

- Legacy invalid coordinates remain stored for correction and are excluded from maps.
- Visited status is independently editable and may differ from check-in dates.
- Startup clears retired spot notes, camera references and pre-upgrade visit records once. Ordinary photos and visited flags survive. This behavior needs explicit upgrade communication.
- Route arrangements and anchors persist. Supplier costs and geometry are session data. Legacy timing fields remain readable for backup/store compatibility.
- Live provider quality, offline images and complete historical iOS upgrade coverage remain unverified.

## Later work and history

Multi-day planning, user location, notifications, cloud sync and social features remain future candidates.

Retired timetable experiments and earlier camera/import milestones are indexed in [history](../changes/archive/route-planning-history.md). They describe earlier behavior and verification.
