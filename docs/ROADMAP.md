# SeichiTabi 1.0

Feature scope is frozen for personal use. [README](../README.md) covers the product and build commands. [Architecture](ARCHITECTURE.md) records the data model, cache and map algorithms. Future work is limited to maintenance, device acceptance and defects found during use.

## Regression checks

The 1.0 baseline passed a clean unsigned Release build for generic iOS using Xcode 27.0 and 99 host tests across 23 suites, including the optional local sample. The app bundle reported 1.0 (1) and excluded the personal Debug catalogue and artwork. Signing, iOS UI tests and device acceptance remain unverified.

Use the [host suite and Release build](../README.md#environment) for regression checks. Host tests exercise isolated stores, guide ordering, deletion, check-ins, backup restore, catalogue ingestion, map selection, image caches, crop geometry and export. Device acceptance remains open.

## Developer device checks

- Verify the legacy snapshot and one-time favorite import before relying on the new library. Confirm saved places, guide reordering, visit deletion and Files backup/restore after relaunch. Older plan data stays in the previous store.
- Check [editor autosave](../changes/editor-autosave.md) and [location checks](../changes/location-verified-check-in.md), including denial, inaccurate fixes and same-day visits.
- Check [Atlas and Anime](../changes/map-first-atlas.md) with permitted data, dense overlaps, zoom transitions, offline relaunch, the compass and tab bar. Verify the [spot card](../changes/atlas-place-card.md) and navigation handoff in both appearances and with larger text.
- Check [photo comparison](../changes/photo-comparison.md) with real HDR and rotated photos, crop controls, Photos permission and exported files.

## Distribution limits

A clean Release install cannot populate Atlas. Cached data may be purged. See [data and distribution](OPEN_SOURCE_READINESS.md) before considering wider distribution. No public service, App Store submission or cloud sync is planned.
