# Current architecture

This describes the committed architecture and explicitly labels unfinished local Visit Log changes, which are excluded from the documentation commit. Source is authoritative; planned capabilities belong in ROADMAP.

## Entry points and layers

`App/SeichiTabiApp.swift` creates a disk-backed SwiftData ModelContainer for PilgrimagePlan and PilgrimageSpot and injects it into ContentView. The unfinished local implementation also registers VisitLog. ContentView provides Home, Ongoing and History tabs with their own navigation stacks.

Views use `@Query`, environment ModelContext, bindings and direct model mutation. Observable ViewModels manage presentation state and coordinate actions; HomeViewModel and PlanDetailViewModel are small presentation helpers, HistoryViewModel filters/counts, OngoingViewModel changes trip state, and ImportPlanViewModel coordinates async import on MainActor. This is lightweight MVVM, not a strict View → ViewModel → Repository pipeline. Preserve that trade-off until a concrete problem warrants extraction.

Services handle external interactions. `PilgrimageImportRepository` is currently a DTO-to-domain mapper, not a database repository. Components provide shared cards/statistics/delete confirmation; Utilities contains presentation support.

## Persisted data and state

- PilgrimagePlan: UUID, anime title string, destination, date, note, completion Boolean, optional cover URL and spots. Its spots relationship explicitly cascades deletion. PlanStatus is a computed pending/completed mapping; there is no persisted ongoing status.
- PilgrimageSpot: name/address, latitude/longitude, favorite and visited flags and an optional remote image URL. The unfinished local implementation adds Visit Logs. There is no independent Anime entity or explicit spot-to-plan property.
- VisitLog (unfinished working-tree implementation): UUID, `date`, optional notes/rating and a nonoptional spot reference. Spot/log inverse and deletion rules are not explicitly annotated; their persistence and deletion behavior needs testing.

The current UI treats spots as plan-owned. It does not implement the earlier proposed shared Anime catalog or explicit many-to-many itinerary model. No schema-version/migration plan is declared. Container initialization failures terminate via fatalError. Some writes explicitly save; others rely on SwiftData autosave. PreviewSampleData uses an in-memory container and has no sample Visit Log; relationship discovery and preview behavior remain unverified.

Ongoing selection and the started flag live in View/ViewModel memory and do not survive app restart. `isVisited` can be edited directly. The unfinished local implementation keeps it independent of logs; consistency semantics are still an open decision.

## Data flows

### Manual planning

CreatePlanView → insert plan into ModelContext → Home's pending-plan query → PlanDetailView. AddSpotView appends a spot to the plan; EditSpotView copies fields into local form state and writes them back on Save. PlanDetail removes a spot from its array and deletes it from ModelContext. History queries completed plans, not Visit Logs.

### External import

CreatePlanView → ImportPlanViewModel → AnitabiAPIService → URLSession GET `https://api.anitabi.cn/bangumi/{id}/lite` → decoded AnitabiBangumiResponse → PilgrimageImportRepository → unsaved plan and spots → explicit user save inserts the plan.

The service checks HTTP success and decodes JSON. The mapper skips geo arrays shorter than two values and interprets their first two entries as latitude/longitude; coordinate ranges are not validated. Dependencies are constructed internally; no injectable network boundary exists. AsyncImage loads remote images; offline image availability is not guaranteed. Live API compatibility was not checked during workflow migration.

### Visit logging — incomplete

In committed code, ActivePilgrimageDashboard calls `checkIn(spot)` to set `isVisited` directly. The unfinished local implementation replaces this with setting `showVisitLogSheet`. No corresponding sheet or selected-spot state connects it to VisitLogEditorView. The editor, if presented, appends/inserts a log, sets visited and attempts a save with `try?`, then dismisses. No saved-log display is implemented. This flow is not accepted or runtime-verified.

## Maps and framework boundaries

MapKit views render model coordinates as markers and adjust camera regions. PlanMapView and PlanMapDetailView duplicate bounding-region calculations; spot maps have similar presentation duplication. CoreLocation coordinate types used by maps do not constitute user-location support. No location manager, nearby detection, route engine, camera service, photos flow or notification integration is implemented. Home's camera button currently prints a message.

## Decisions and limitations

Keep Apple frameworks and the existing small MVVM structure. Prioritize one reliable text/date Visit Log flow before photos, camera or location features. Do not introduce a generic persistence layer, cloud backend or source reorganization for workflow migration.

Known concerns include invalid default/manual coordinates and temporary ongoing state. The unfinished local Visit Log work also introduces implicit log relationship semantics, silent save errors, old-store compatibility questions and independent visited/log state. These are tracked with verification work in ROADMAP. Future schema or ownership changes must record the chosen rule here and verify existing data safety.
