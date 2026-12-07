# Current architecture

This describes the implemented architecture, including one-tap check-in. Source establishes actual implementation; [specs](../specs/README.md) define confirmed expected behavior, with approved active deltas in [changes](../changes/README.md). Surface disagreements rather than treating implementation as product approval. ROADMAP tracks priorities and status; lasting technical decisions belong here or in other docs.

## Entry points and layers

`App/SeichiTabiApp.swift` opens the disk-backed SwiftData store through PilgrimageStore and injects it into ContentView after startup cleanup succeeds. ContentView provides Home, Ongoing, History and Settings tabs with their own navigation stacks. Settings stores the system/light/dark appearance preference using AppStorage (UserDefaults); ContentView applies the preferred color scheme at the shared root. The default follows the system and does not change SwiftData models.

Settings stores map preferences in UserDefaults. The retained AVFoundation camera has no user entry point; its reference preferences remain stored but are hidden. PlanMapView filters visited/invalid locations through PlanMapLayout before both rendering and framing; SpotMapView always keeps its single location. Both map views observe the preferred Standard/Satellite style through AppStorage.

BackupService maps the current model graph to a versioned Codable value snapshot (JSON with embedded base64 photo bytes). Version 2 exports plan and check-in IDs, flags, provenance, ordinary spot photos and check-in dates. Restoring v1 drops the retired Spot Note, Camera Reference and all old Visit Logs. App preferences are excluded. A restore validates the complete archive before mutation, skips whole existing plan IDs, rejects incoming log IDs already attached to another local plan, builds fresh plan-owned spot/log graphs, and saves through a separate ModelContext with autosave disabled. Failure rolls back only that context; pending edits in other contexts are not saved or discarded. Existing plans are never merged or overwritten, so restoring an older backup cannot recover missing records inside a plan still present locally. Current IDs are rechecked at restore time. The backup format version is independent of SwiftData store migration. Finite invalid legacy coordinates remain intact; nonfinite values are rejected because SQLite may normalize NaN on save. Settings uses the system file exporter/importer with security-scoped file access and confirmation before restore. These actions are local and do not send data to a server. Version/build, an embedded guide and a Link to Rinko-krdk/SeichiTabi/issues/new with a URL-encoded feedback template complete About & Help. Opening the link does not submit an issue; the user reviews and submits it on GitHub.

Views use `@Query`, environment ModelContext, bindings and direct model mutation. Observable ViewModels manage presentation state and coordinate actions; HomeViewModel and PlanDetailViewModel are small presentation helpers, HistoryViewModel filters/counts, OngoingViewModel changes trip state, and ImportPlanViewModel coordinates async import on MainActor. This is lightweight MVVM, not a strict View → ViewModel → Repository pipeline. Preserve that trade-off until a concrete problem warrants extraction.

Services handle external interactions. `PilgrimageImportRepository` is currently a DTO-to-domain mapper, not a database repository. Components provide shared cards/statistics/delete confirmation; Utilities contains presentation support.

## Pilgrimage Planning

Plan Detail opens the spatial planner. SpatialRouteModel holds selected locations, the current arrangement, a separate recommendation and session-only route responses. SpatialRoutePlanner uses directed walking costs, bounded candidate orders and dynamic programming for fixed-order splits. Geographic distances guide inter-group ordering and optional anchors. Refresh preserves the arrangement; applying a recommendation starts geometry acquisition for adopted legs.

ValhallaWalkingProvider uses ValhallaMatrix for deduplicated sources and targets and for indexed response decoding. WalkingHTTPClient provides bounded requests, retries, cancellation and in-flight deduplication. Matrix costs and polyline geometry have separate failure states. RouteMapLink provides the actual connection endpoints and mode to Apple Maps or Google Maps.

RoutePlanningSettings optionally holds the saved spatial arrangement inside its existing encoded payload. Spot references use routePlanningID, and deletion removes affected references in the same save. Backups use v3 with spatial arrangements and v2 otherwise, with v1–v3 imports supported. Legacy timing fields remain decodable and round-trip through the compatibility payload. [Design and acceptance](../changes/spatial-pilgrimage-planning/design.md) · [Historical M1–M4 baseline](../changes/route-planning-redesign/tasks.md)

## Persisted data and state

- PilgrimagePlan: UUID, plan-name string (stored in the legacy animeTitle field), destination, date, note, completion Boolean, hasStarted Boolean (default false), optional cover URL and spots. Its spots relationship explicitly cascades deletion. PlanStatus maps completed first, then hasStarted to ongoing, otherwise pending. Reopening a completed plan resets both flags to pending and preserves visit data.
- PilgrimageSpot: name/address, latitude/longitude, favorite and visited flags, optional remote and local photos, optional Anitabi source and attribution fields, and owned Visit Logs. The retired note and external-storage camera reference remain optional compatibility attributes.
- VisitLog: UUID, `date` and a nonoptional Spot reference. The retired optional notes, photo and snapshot attributes remain for store compatibility. PilgrimageSpot.visitLogs explicitly cascades deletion and declares the inverse VisitLog.spot. Deleting a plan cascades through spots and check-ins.

The UI treats spots as plan-owned. Startup uses SwiftData inferred migration to add a cleanup marker entity. PreviewSampleData uses an in-memory store.

Plan ongoing status and visit data persist. The selected plan and OngoingViewModel.activePlanID are session-only: Start/Resume explicitly saves ongoing status before opening the active dashboard; Stop only clears the active session and returns to Ready. Multiple plans can remain ongoing. App restart opens Ready; fallback selection prefers the earliest ongoing plan, then the earliest pending plan. Empty plans cannot start. Completing a plan explicitly saves before leaving the dashboard; only completed plans enter History.

PlanStatusSaveService handles state writes from Ongoing and plan detail. A failed save restores the original two flags, keeps the current page/session and reports an error without rolling back unrelated context edits. As with VisitLog saving, an explicit save includes all pending edits in the shared ModelContext. Ready uses the shared plan card without its navigation hint, followed by PlanProgressView and Start/Resume; the active dashboard uses the same progress component. Completion requires confirmation, while Stop is a separate visible action.

`isVisited` can be edited directly and independently of check-in dates. Saving a check-in marks the spot visited and suppresses repeat check-ins until the flag is manually cleared.

## Data flows

### Manual planning

CreatePlanView and EditPlanView share PlanDraft and PlanFormFields. Creation uses an explicit submit and removes the attempted creation on failure. Edit Plan and Edit Spot use local field drafts with EditorAutosave. It debounces text per field, defers the coordinate pair until the user leaves the coordinate controls, and immediately attempts changes to date, flags and photos. Close flushes eligible pending changes and prompts before discarding unfinished input. See the [active change](../changes/editor-autosave.md) for the delta from the [plan editing baseline](../specs/plan-editing.md).

PlanSaveService and SpotSaveService explicitly save field edits through the shared ModelContext and check that the target is available. Failure restores the attempted field or coordinate pair and leaves the draft available for retry. Explicit saves also include other pending context changes. The plan name uses the stored animeTitle field.

CreatePlanView → PlanSaveService.create → explicit ModelContext save → Home's pending-plan query → PlanDetailView. AddSpotView opens external Apple Maps and imports a user-pasted place link. AppleMapsLinkService accepts HTTPS Apple Maps links, expands short links through bounded Apple-only redirects, and extracts coordinates, name and address without search or reverse geocoding. Viewport-only and route links are rejected. Links without coordinates require manual entry; no center coordinate or geocoded guess is used. Imported values are drafts until explicit saving. Existing map previews remain. The external Maps button uses the maps URL scheme to target the installed app. Add/edit forms use PhotosPicker for an optional local spot photo; SpotPhotoEncoding downsamples to 1600 pixels and JPEG before saving. photoData is an optional SwiftData external-storage attribute, with prior-schema migration, save/reopen and deletion tests on macOS. Local photos take precedence over remote images; removing a local photo restores the existing remote fallback. Add Spot saves the draft photo when the user submits, and Edit Spot saves after selection processing completes. Failed saves restore the original bytes. Apple Maps shared URLs do not supply a photo for import. The earlier in-app picker and its service are retained in source but no longer exposed in the add flow. PilgrimageDeleteService handles Home/History plan deletion and PlanDetail spot deletion: capture the owned graph, delete and explicitly save; on failure reinsert only the captured graph and restore its relationships. Views report errors and allow retry. Confirmation explains that logs are deleted too. Explicit saves include all pending changes in the shared context; recovery never calls context-wide rollback. History queries completed plans, not Visit Logs.

### Anitabi spot selection

Plan Detail offers manual entry and Anitabi single-spot selection. Bangumi search and pagination run independently of Anitabi availability. Selecting a work requests Anitabi point details. The picker converts rows to value candidates with optional coordinates, discards invalid identities and duplicate keys, and ignores stale responses. Failure keeps the selected work available for retry, opening its web map or proceeding to manual entry. Empty results have their own message and the same map and manual actions.

A selected candidate initializes AddSpotView with its name, work, source and any valid point coordinates. Users can open the matching Anitabi point link when supplied, or its work map, and return with the form intact. Manual entry and Apple Maps links fill the editable coordinate fields. Save requires a valid point coordinate, and screenshot previews with attribution remain remote. SpotSaveService validates the plan and rechecks the Anitabi source key within the plan before inserting. The final spot uses the existing source and attribution fields. This flow uses the existing schema and backup format. The earlier plan creation and batch import entry points remain hidden.

### Check-in and one-time cleanup

ActivePilgrimageDashboard calls VisitLogSaveService for an unvisited spot. The service inserts a date-only record, sets Visited and explicitly saves the shared context. Failure removes the attempted log, restores the flag and surfaces a retry message. The editor reads dates newest first, including spots whose flags were manually edited. History queries completed plans.

PilgrimageStore clears the retired Spot attributes and deletes every pre-upgrade Visit Log in a dedicated, non-autosaving context before exposing the app. The cleanup and its store-local marker commit together. On failure the app shows a retry screen and keeps the existing database. The marker prevents subsequent launches from deleting new check-ins and is excluded from JSON backups. See the [active change](../changes/spot-check-in-simplification.md).

## Maps and framework boundaries

PlanMapView is shared by plan cards, plan detail and the active Ongoing dashboard. Expanded PlanMapDetailView composes it rather than maintaining a second camera implementation. PlanMapLayout filters non-finite/out-of-range coordinates and computes bounded regions. With no valid coordinates, maps show an empty state; invalid spots remain in the list. Only coordinate changes reframe the map; changing visit flags or names does not reset user pan/zoom. Ongoing enables visited/not-visited marker symbols, colors and descriptive titles, while plan-card maps remain noninteractive.

The maps use CoreLocation coordinate types for display. User-location tracking, nearby detection and notifications remain deferred.

Debug uses the public Valhalla demo. Release supplies its matrix and route URLs through `SEICHITABI_VALHALLA_MATRIX_URL` and `SEICHITABI_VALHALLA_ROUTE_URL`; both checked-in Release values are empty. The planner can organize stops while walking estimates are missing, and marks unavailable matrix or geometry data. [Build configuration](../README.md#environment)

The hasStarted change relies on SwiftData's inferred migration for a defaulted Boolean; no versioned production schema or reset is introduced. OngoingMigrationTests snapshots the prior working schema (including VisitLog) and checks preserved IDs, plan status, spots and logs on an isolated disk store. The host test runner copies unchanged business sources into a temporary macOS Swift package; those results do not establish all historical upgrades or iOS runtime behavior.

## Decisions and limitations

VisitLogMigrationTests also snapshots the actual pre-VisitLog plan/spot declarations from Git commit e6ed564. On macOS, an isolated disk store upgrades directly to the current schema while retaining plan IDs, metadata, completion, empty plans, spot values and manually visited flags without fabricating logs. Missing optional fields remain nil and hasStarted defaults false; invalid old coordinates are retained until corrected. The migrated store supports spot photos, plan editing, new check-ins, reopening and plan/spot cascade deletion. This verifies that specific historical path on macOS, not all historical versions or iOS runtime upgrades.

Keep Apple frameworks and the existing small MVVM structure. Do not introduce a generic persistence layer, cloud backend or source reorganization for workflow migration.

Known concerns include broader historical-store compatibility and independent visited/log state. Plan/spot/log deletion, failure recovery and legacy migration have host coverage; iOS migration and interactive deletion still require developer acceptance. Current check-in, error presentation and upgrade behavior on iOS require developer verification. These are tracked with verification work in ROADMAP. Future schema or ownership changes must record the chosen rule here and verify existing data safety.

The rated VisitLog schema remains a historical test fixture. Current app startup clears all pre-upgrade Visit Logs regardless of whether their earlier schema included a rating.

### Coordinate boundaries and relationship migration

SpotCoordinate is the shared finite/range validator used by manual entry, import and map layout. CoordinateFields accepts full decimal strings, optional sign, the current locale decimal separator or a period; grouping and exponent input are rejected. Empty, malformed and out-of-range values cannot be saved. Edit drafts expand stored scientific notation without changing the represented value. Existing invalid data remains stored until corrected and is never clamped or reset. SpotMapDetailView composes the guarded SpotMapView; invalid draft coordinates show an unavailable state and cannot open the expanded map.

The explicit cascade/inverse relationship uses inferred migration without resetting stores. DeletionMigrationTests snapshots the preceding rating-free schema; rated historical migration tests also exercise deletion after migration and reopening. Host tests cover empty/multiple-log cascades, unrelated data preservation, targeted failure recovery and retries. macOS results do not establish iOS runtime or every historical upgrade. The e6ed564 pre-VisitLog path now has focused host coverage as described above.
