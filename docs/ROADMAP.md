# SeichiTabi roadmap

This file tracks current work and verification gaps. Expected behavior lives in [specs](../specs/README.md), active records in [changes](../changes/README.md), and architecture in [ARCHITECTURE](ARCHITECTURE.md). Source and tests establish implementation evidence.

## Development status

Phase 1 (feature cleanup), Phase 2 (four-tab product restructure) and Phase 3 (data model redesign) are implemented. **Phase 5 is the final active development phase**; it closes the project. Phase 6 is canceled. The app is personal-only: no App Store release or public distribution is planned.

## Current product

The primary flow is explore Atlas → open a work in Anime → save places → organize guides → record visits.

- Atlas and Anime share the Atlas catalogue and coordinate data. Atlas is the default tab.
- Collection contains Favorites, Visited, My Guides, All Places and Custom Places.
- Saved places are independent of guides; one place can belong to several guides.
- Places keep one local photo, an optional note, favorite state and dated visit records.
- Guides keep a name, optional note, ordered places and a map.
- Backups cover guides, places, guide order, notes, favorites, photos and visits.

The library uses `Guide`, `GuidePlace`, `SavedPlace` and `VisitLog`. `SavedPlace.isVisited` is derived from visit records; favorites use a single `isFavorite` flag. The old plan/status/route models and the UserDefaults Atlas favorites system are removed.

## Data migration

The new app opens a new store and leaves the old store untouched. Before first use it makes a verified snapshot under `LegacyStoreBackup/snapshot-<id>/`. Old guides, spots, photos and visits are not migrated automatically. Atlas favorites are imported once, idempotently. Old v1–v3 plan backups are not supported; the current backup format is `SeichiTabiLibrary` version 1.

## Atlas and Anime

Atlas reads cached coordinates first across build configurations; a personal Debug sample can seed the cache. Release still excludes the sample and static downloader. Debug can display Bangumi covers and refresh coordinates through authorized cache-first downloads. Live endpoint and screenshot checks remain pending permission confirmation. The prototype provides local work search, viewport marker limits and source-attributed place details. Incomplete curated Series filtering was removed. iPhone interaction and performance checks remain developer-run. [Prototype acceptance](../changes/map-first-atlas.md)

Atlas hides markers at country scale, samples at regional scale and restores normal density as the camera zooms in. The MapScale is placed inside the safe area. The place card keeps its 16:9 hero, Apple Maps navigation, Favorite, Add to Guide and Check In actions. Saved places link to personal details. Check In uses foreground location within 100 m and a same-day write guard; GPS, permission and existing-store behavior await iPhone acceptance. [Check-in acceptance](../changes/location-verified-check-in.md) · [Place card checks](../changes/atlas-place-card.md)

## Remaining work

- Phase 5 verification: developer device checks for the new store, Atlas favorite import, guide/place/visit flows and backup restore.
- Confirm the old store backup exists before removing or ignoring any legacy data.
- Live Atlas catalogue, screenshot and performance checks remain pending.
- Compare Photos uses a vertical stack, optional capture footer, and PNG export saved to Photos. iPhone acceptance is developer-run. [Change record](../changes/photo-comparison.md)
- No App Store release, public backend, cloud sync or production data distribution is planned.
- Collection favorite/guide/visit behavior is implemented; no further collection features are planned.

## Regression checks

Use the [README commands](../README.md#environment) for host tests and generic iOS compilation. UI testing is developer-run.

Current verification on Xcode 27.0 passed **69 host tests across 17 suites** (one local-sample test skipped) and generic iOS Debug build-for-testing. Simulator/device checks were not run.

Phase 4 changes are implemented in the working tree and await developer iPhone acceptance. Focused host checks passed for Atlas parsing/filtering/cache, saved-place identity and snapshots, favorite import, Guide ordering and legacy backup retry/integrity. Generic iOS Debug build-for-testing passed. No Simulator or device interaction was run by the agent.

The host suite covers place identity/deduplication, multi-guide membership, guide deletion, place deletion, visit derivation, coordinates/maps, photo persistence, Atlas favorite import, backup round-trips, failure rollback and Atlas viewport display thresholds.

## Compatibility and known limits

- The old SwiftData store is retained on disk but not migrated. The new store starts with the imported Atlas favorites only.
- Old v1–v3 backups are not importable.
- One local photo per saved place; place notes and guide notes are independent.
- Deleting a guide never deletes saved places or visits.
- Atlas catalogue data remains external; only per-place snapshots are stored.
- Live Atlas provider quality, offline images and complete historical upgrade coverage are not verified.
