# Current architecture

This describes the implemented architecture, including the partial Visit Log workflow. Source is authoritative; planned capabilities belong in ROADMAP.

## Entry points and layers

`App/SeichiTabiApp.swift` creates a disk-backed SwiftData ModelContainer for PilgrimagePlan, PilgrimageSpot and VisitLog and injects it into ContentView. ContentView provides Home, Ongoing and History tabs with their own navigation stacks.

Views use `@Query`, environment ModelContext, bindings and direct model mutation. Observable ViewModels manage presentation state and coordinate actions; HomeViewModel and PlanDetailViewModel are small presentation helpers, HistoryViewModel filters/counts, OngoingViewModel changes trip state, and ImportPlanViewModel coordinates async import on MainActor. This is lightweight MVVM, not a strict View → ViewModel → Repository pipeline. Preserve that trade-off until a concrete problem warrants extraction.

Services handle external interactions. `PilgrimageImportRepository` is currently a DTO-to-domain mapper, not a database repository. Components provide shared cards/statistics/delete confirmation; Utilities contains presentation support.

## Persisted data and state

- PilgrimagePlan: UUID, anime title string, destination, date, note, completion Boolean, hasStarted Boolean (default false), optional cover URL and spots. Its spots relationship explicitly cascades deletion. PlanStatus maps completed first, then hasStarted to ongoing, otherwise pending. Reopening a completed plan resets both flags to pending and preserves visit data.
- PilgrimageSpot: name/address, latitude/longitude, favorite and visited flags, an optional remote image URL and Visit Logs. There is no independent Anime entity or explicit spot-to-plan property.
- VisitLog: UUID, `date`, optional notes/rating and a nonoptional spot reference. Spot/log inverse and deletion rules are not explicitly annotated; save/reload behavior has focused tests; deletion behavior remains unverified.

The current UI treats spots as plan-owned. It does not implement the earlier proposed shared Anime catalog or explicit many-to-many itinerary model. No schema-version/migration plan is declared. Container initialization failures terminate via fatalError. Some writes explicitly save; others rely on SwiftData autosave. PreviewSampleData uses an in-memory container and has no sample Visit Log; relationship discovery and preview behavior remain unverified.

Plan ongoing status and visit data persist. The selected plan and OngoingViewModel.activePlanID are session-only: Start/Resume explicitly saves ongoing status before opening the active dashboard; Stop only clears the active session and returns to Ready. Multiple plans can remain ongoing. App restart opens Ready; fallback selection prefers the earliest ongoing plan, then the earliest pending plan. Empty plans cannot start. Completing a plan explicitly saves before leaving the dashboard; only completed plans enter History.

PlanStatusSaveService handles state writes from Ongoing and plan detail. A failed save restores the original two flags, keeps the current page/session and reports an error without rolling back unrelated context edits. As with VisitLog saving, an explicit save includes all pending edits in the shared ModelContext. Ready uses the shared plan card without its navigation hint, followed by PlanProgressView and Start/Resume; the active dashboard uses the same progress component. Completion requires confirmation, while Stop is a separate visible action.

`isVisited` can be edited directly. Saving a Visit Log marks it visited. Manual visited changes remain available and do not require a log; visited spots remain disabled in check-in. A global log-driven visited rule and deletion semantics are deferred.

## Data flows

### Manual planning

CreatePlanView → insert plan into ModelContext → Home's pending-plan query → PlanDetailView. AddSpotView appends a spot to the plan; EditSpotView copies fields into local form state and writes them back on Save. PlanDetail removes a spot from its array and deletes it from ModelContext. History queries completed plans, not Visit Logs.

### External import

CreatePlanView → ImportPlanViewModel → AnitabiAPIService → URLSession GET `https://api.anitabi.cn/bangumi/{id}/lite` → decoded AnitabiBangumiResponse → PilgrimageImportRepository → unsaved plan and spots → explicit user save inserts the plan.

The service checks HTTP success and decodes JSON. The mapper skips geo arrays shorter than two values and interprets their first two entries as latitude/longitude; coordinate ranges are not validated. Dependencies are constructed internally; no injectable network boundary exists. AsyncImage loads remote images; offline image availability is not guaranteed. Live API compatibility was not checked during workflow migration.

### Visit logging — incomplete

ActivePilgrimageDashboard → OngoingViewModel.checkIn(spot) → optional checkInSpot → OngoingView's item-based sheet → VisitLogEditorView. Visited spots are rejected by checkIn and disabled in the dashboard. Dismissing the sheet clears the selection; form fields are temporary state and cancellation does not mutate persisted models.

VisitLogSaveService synchronously inserts a log, ensures it is associated with the spot once, sets visited and explicitly saves the shared ModelContext. On success the editor dismisses and model observation updates progress. On failure it removes only the new log/association, restores the original visited flag and rethrows; the editor retains inputs and presents an error for retry. It does not call context-wide rollback. Explicit saving also saves other pending changes in the shared context.

The service accepts an internal save closure for deterministic failure tests; the default calls ModelContext.save(). Tests use isolated stores and cover preserving existing logs/unrelated pending edits, retry without duplicates, progress and disk-store reopening. These tests do not establish real disk-failure behavior, interactive sheet behavior or compatibility with pre-VisitLog stores. Saved-log display is not implemented.

## Maps and framework boundaries

PlanMapView is shared by plan cards, plan detail and the active Ongoing dashboard. Expanded PlanMapDetailView composes it rather than maintaining a second camera implementation. PlanMapLayout filters non-finite/out-of-range coordinates and computes bounded regions. With no valid coordinates, maps show an empty state; invalid spots remain in the list. Only coordinate changes reframe the map; changing visit flags or names does not reset user pan/zoom. Ongoing enables visited/not-visited marker symbols, colors and descriptive titles, while plan-card maps remain noninteractive.

CoreLocation coordinate types used by maps do not constitute user-location support. No location manager, nearby detection, route engine, camera service, photos flow or notification integration is implemented. Home's camera button currently prints a message.

The hasStarted change relies on SwiftData's inferred migration for a defaulted Boolean; no versioned production schema or reset is introduced. OngoingMigrationTests snapshots the prior working schema (including VisitLog) and checks preserved IDs, plan status, spots and logs on an isolated disk store. The host test runner copies unchanged business sources into a temporary macOS Swift package; those results do not establish all historical upgrades or iOS runtime behavior.

## Decisions and limitations

Keep Apple frameworks and the existing small MVVM structure. Prioritize one reliable text/date Visit Log flow before photos, camera or location features. Do not introduce a generic persistence layer, cloud backend or source reorganization for workflow migration.

Known concerns include invalid default/manual coordinate entry, broader historical-store compatibility and spot-map duplication. Visit Log still has implicit deletion relationships and independent visited/log state. Interactive cancellation, draft reset, error presentation and the redesigned Ongoing UI require developer verification. These are tracked with verification work in ROADMAP. Future schema or ownership changes must record the chosen rule here and verify existing data safety.
