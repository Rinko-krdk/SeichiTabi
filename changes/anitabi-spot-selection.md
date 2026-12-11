# Anitabi single-spot selection

Status: awaiting acceptance. The developer approved the single-spot workflow and chose to keep the entry visible with a work-map fallback when Anitabi details are unavailable.

## Behavior and design

- An existing plan offers manual entry and Anitabi selection from the add menu. Search and pagination use Bangumi. Choose a work to load details from Anitabi, then choose one spot. Valid point coordinates prefill the form. Missing or invalid coordinates leave the fields empty and keep the spot selectable. The user can open the supplied Anitabi point link or work map, then return and fill coordinates manually or through an Apple Maps place link.
- Distinguish an empty list from an unavailable response. Empty and failed results offer the work map and manual entry. Failed detail requests can be retried without reselecting the work. Changing work or closing the picker invalidates outstanding responses.
- A selected spot supplies the name, work and source metadata. Screenshots with attributable sources may be displayed remotely. The draft stays in view state until explicit save. A valid name and coordinate are required, and the source key must be unique within the target plan. Save failure leaves inputs available for retry. Camera Reference was subsequently retired by the [Spot and check-in change](spot-check-in-simplification.md).
- Existing SwiftData and backup fields hold the result. The scope is single-spot entry within an existing plan. The prior plan creation and batch import implementations were removed during pre-release cleanup. Earlier behavior is indexed in the [history](archive/route-planning-history.md).

## Verification

- Historical implementation verification passed a generic iOS Simulator-target build, without starting Simulator.
- Historical implementation verification passed 114 macOS host tests across 21 suites, including search and pagination, simulated 403 and retry, empty results, stale requests, mixed coordinate validity, source links, duplicate identities, save failure and retry, per-plan deduplication, target deletion in another context and disk reopening.
- Cleanup verification passed 85 host tests across 22 suites and generic iOS build-for-testing. Current picker and source persistence coverage remain in [AnitabiDetailsTests](../SeichiTabiTests/AnitabiDetailsTests.swift) and [ImportSourceMigrationTests](../SeichiTabiTests/ImportSourceMigrationTests.swift).
- Pending: live API availability on the target network and developer device acceptance for point and work map links, app switching and draft retention, Apple Maps paste, map position, explicit save and the interface shown when Anitabi cannot load.
