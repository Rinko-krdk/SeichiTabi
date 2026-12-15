# Current architecture

This describes the implemented architecture. Source establishes actual behavior; [specs](../specs/README.md) define confirmed expected behavior and [ROADMAP](ROADMAP.md) tracks status and verification. The app is a personal project with no App Store distribution.

## Entry points and layers

`App/SeichiTabiApp.swift` opens the new library store through `AppStore` and injects it into `ContentView`. The four tabs are Atlas, Anime, Collection and Settings. Atlas opens by default. Atlas and Anime share one `AtlasViewModel` and the same Atlas catalogue; Collection does not use the Atlas view model.

`ContentView` owns the selected tab and the pending Atlas work filter. A work selected in Anime sets that filter and switches to Atlas. Views own composition, bindings, `@Query` and sheet/search state. `AtlasPlaceDetailModel` loads a place card; `AtlasViewModel` coordinates the catalogue. Services handle external APIs and explicit persistence operations. There is no repository layer or generic persistence wrapper.

## Persisted data

Four SwiftData models:

- `Guide`: UUID, name, optional note, creation date and `GuidePlace` entries.
- `GuidePlace`: UUID, position, added date, nonoptional `Guide` and `SavedPlace` references.
- `SavedPlace`: UUID, name, address, coordinates, optional note, creation date, favorite flag, one local photo, remote image URL, Anitabi source fields and snapshot labels.
- `VisitLog`: UUID, visit timestamp, optional local-day identifier for verified check-ins and a nonoptional `SavedPlace` reference. Older visits have no day identifier.

Relationships and delete rules:

- `Guide.entries` and `SavedPlace.guideEntries` both cascade into `GuidePlace`; deleting either parent removes the connection, while deleting a `GuidePlace` only removes the place from that guide.
- `SavedPlace.visitLogs` cascades into `VisitLog`; deleting a saved place deletes its visits.
- `GuidePlace.guide` and `GuidePlace.place` are nonoptional parents. A place can appear in many guides; the service prevents a duplicate place within one guide.

`SavedPlace` is independent of guides. Its `atlasKey` is derived from `anitabiBangumiID` and `anitabiPointID`; custom places have no key. The service reuses an existing place for the same key, so an Atlas place has one local identity across Atlas favorite, Anime, guides and visits. No database unique constraint is used; the service performs the lookup and creation on the main actor.

`SavedPlace.isFavorite` is the single favorite state for places. `isVisited` is computed from `visitLogs.isEmpty`, not stored. Deleting the last visit therefore returns the place to not visited. Guide membership does not affect either state.

The place snapshot stores the name, coordinate, work title, source labels and remote image URL needed when the Atlas catalogue is unavailable. The full Atlas catalogue is never imported into SwiftData.

## Store and migration

`AppStore` uses a new schema and store URL under `Application Support/SeichiTabi/SeichiTabi.store`. Before opening it, the app copies the old `default.store`, its sidecars and matching support files into a staged directory, verifies the copied file list and SHA-256 checksums, then publishes a completed snapshot under `SeichiTabi/LegacyStoreBackup`. An interrupted attempt stays separate and a later launch retries with a new snapshot. The old store is not deleted or migrated. A copy failure stops the new store from opening.

`AtlasFavoritesImporter` reads the retired `atlasFavoriteLocations.v1` UserDefaults payload once, creates or marks matching `SavedPlace` records, and sets an import marker. It is idempotent (including across relaunches) and uses a separate ModelContext. A failed import leaves the marker unset and does not block the library.

Old v1–v3 plan backups are not decoded. The new backup format is `SeichiTabiLibrary` version 1.

## Data flows

### Guides and places

Collection queries all `Guide` and `SavedPlace` records. Favorites, Visited and Custom Places are derived queries over `isFavorite`, `isVisited` and the absent Atlas key; All Places exposes every saved place, including places that are no longer in any guide.

Create Guide and Edit Guide use `GuideService`. Guide detail shows `entries` sorted by `position`, supports adding a new or existing place, removing a connection and reordering. Deleting a guide removes only the guide and its `GuidePlace` records.

Add Place uses manual fields or a pasted Apple Maps link. `SavedPlaceService.create` inserts the place and optional GuidePlace in one save. Place detail edits name, favorite, photo and coordinates through `SavedPlaceService`; address and note are no longer shown or edited (their persisted fields remain for compatibility). `EditorAutosave` keeps the existing field-level save behavior.

Deleting a saved place runs in a separate ModelContext, cascades its visits and guide connections, and never deletes guides. Deleting a guide does the reverse and never deletes places. Removing a GuidePlace leaves the place, photo, favorites and visits untouched.

### Atlas and Anime

Atlas and Anime use `AtlasCatalogueStore`, `AnitabiAtlasClient`, `AtlasLocalMedia`, `AtlasWorkCovers` and the optional Debug public-screenshot fallback. Atlas reads cached coordinates first in every configuration. A bundled Debug sample can seed or repair that shared cache; Release does not bundle the sample or enable static downloads. Detail shards and screenshots stay outside SwiftData. Network work covers are decoded to 128 px thumbnails, held in an in-memory `NSCache`, and persisted as JPEGs under `Caches/AtlasCovers` keyed by work ID so covers survive relaunch without re-downloading.

The Atlas place card's Favorite action calls `SavedPlaceService.toggleFavorite`; Add to Guide ensures the same `SavedPlace` and creates a `GuidePlace`; Check In opens the shared foreground location flow. A place already saved is reused rather than duplicated; a failed identity fetch aborts creation. Available image/source metadata fills existing snapshot fields without replacing personal edits. The card links to `PlaceDetailView` for personal photos and editing. The Favorite state is read from `SavedPlace`, not UserDefaults. Collection exposes favorite places independently of favorite works.

Anime Favorites Only intersects catalogue search with the shared `AtlasViewModel.favoriteWorkIDs` set. The list and detail buttons toggle the same work ID. UserDefaults stores only IDs under `animeFavoriteWorkIDs.v1`, independent of SwiftData, library backups and catalogue availability.

`AnimeView` owns the work browser and spot list. `AtlasViewModel.spotThumbnail` resolves bundled artwork, authorized catalogue images or the Debug public fallback. `AtlasLocalMedia` shares one 320 px preview pipeline across visible rows and filtered markers. Concurrent loads share a task. Remote previews use a 16 MB memory cache and atomic JPEG writes under `Caches/AtlasSpotThumbnails` keyed by spot and URL. A local lookup preserves public titles and cache keys across launches. Batched oldest-first trimming targets 100 MB. Cache loss affects only previews.

### Photo comparison

Atlas and Place Detail share `ComparePhotosView`. The comparison session keeps the current PhotosPicker file representation in memory. Saved places persist the supplied bytes in external SwiftData storage. `ComparisonCanvas` shares the vertical layout and optional capture footer between preview and full-resolution PNG export. `ComparisonReferenceLoader` reads original local bytes or authorized remote references independently of the preview cache. Automatic and manually selected references share the same crop and export flow. `ComparisonShareImage` handles color and HDR conversion. The app requests add-only Photos access when saving.

### Visits

`CheckInLocationService` requests one foreground CoreLocation fix with When In Use permission. `VisitCheckInPolicy` validates the fix's coordinate, age, horizontal accuracy and distance against the centralized 100 m radius. `SavedPlaceService.checkIn` repeats validation and checks for a same-day visit in the write context before saving the actual time and local-day identifier; it rolls back a failed insert. The Place Detail section and Atlas sheet call this same path. `VisitLogsSection` keeps a separate history and deletion action. `isVisited` remains derived from all historical visits. No background tracking or independent visited toggle is used.

### Backup

`BackupService` exports guides, ordered guide entries, saved places (including notes, favorites, photos and source snapshots) and visits, including optional local-day identifiers. Existing version 1 archives without the identifier still decode. The archive is validated before export and restore: unique IDs, unique Atlas keys, finite dates/coordinates and valid references. Restore uses a separate non-autosaving context and rollback on failure. Existing guide IDs are skipped; places and visits are merged by ID or Atlas key.

## Maps and settings

`PlaceMapLayout` validates coordinates and computes bounded regions for `GuideMapView` and `PlaceMapView`. `GuideMapView` is shared by guide detail and compact previews; `PlaceMapView` shows one place. Both observe Standard/Satellite through AppStorage. Only multi-place maps apply the show-visited preference. Guide connectors hand walking directions to Apple Maps or Google Maps, with a web fallback for Google Maps. Invalid coordinates are excluded from maps but remain editable.

Unfiltered Atlas uses the geographic span of the visible map rectangle. It hides markers at country scale, uses a 4×6 grid at regional scale and chooses a 3×4, 5×7 or 8×12 grid by camera distance at normal density. The highest priority in each occupied cell wins. Hysteresis at 190/205 km and 45/55 km prevents flicker.

Filtering bypasses the grid. `MapReader` projects every matching spot independently, allowing overlap at real coordinates. Camera distance selects 10 pt dots above 25 km, 40×30 pt previews in the city and 64×48 pt previews below 2.5 km, with 10% hysteresis. Missing images stay selectable as dots. Only on-screen city and street annotations request previews. The scale and compass sit above the tab bar.

Settings stores appearance and map preferences in UserDefaults. Backup files use Files import/export. The library stays local. Users choose the destination for file backups and external directions. The public screenshot path is Debug-only.

## Decisions and limits

- One local photo per saved place; the guide has the only free-form note besides the optional place note.
- Guides are ordered through `GuidePlace.position`; reorder is explicit in guide detail.
- Old guide/place/photo/visit data is not migrated. The old store is retained and copied; the developer must verify the backup before relying on the new library.
- Atlas favorites are the only legacy user data imported automatically.
- No full Atlas catalogue, cloud sync, public backend or App Store release is part of the project.
