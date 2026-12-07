#!/usr/bin/env python3
"""Run platform-independent business checks on macOS, without Simulator.

Copies unchanged project sources into a disposable Swift package. This checks
SwiftData on macOS; iOS runtime behavior and UI still require developer testing.
"""

from pathlib import Path
import shutil
import subprocess
import tempfile


def main():
    repository = Path(__file__).resolve().parents[1]
    sources = [
        "Services/RoutePlanning/RoutePlanningProblem.swift", "Services/RoutePlanning/RouteEvaluator.swift",
        "Services/RoutePlanning/ClusterPlanner.swift", "Services/RoutePlanning/RoutePlanner.swift", "Services/RoutePlanning/RoutePlanningSnapshot.swift",
        "Services/RoutePlanning/SimulatedTransitProvider.swift", "Services/RoutePlanning/TransitRouting.swift", "Services/RoutePlanning/TransitCostBroker.swift",
        "Services/RoutePlanning/MapKitTransitProvider.swift", "Services/RoutePlanning/GlobalScheduleEvaluator.swift",
        "Services/RoutePlanning/RouteMapLink.swift", "Services/RoutePlanning/GroupedRoutePreview.swift", "ViewModels/GroupedRoutePreviewModel.swift",
        "Services/RoutePlanning/TransitSchedulePipeline.swift", "Services/RoutePlanning/HierarchicalJourneyPlanner.swift",
        "Services/RoutePlanning/WalkingRouting.swift", "Services/RoutePlanning/WalkingHTTPClient.swift",
        "Services/RoutePlanning/ValhallaWalkingProvider.swift", "Services/RoutePlanning/WalkingClusterPipeline.swift",
        "Services/RoutePlanning/WalkingTravelTime.swift", "Services/RoutePlanning/WalkingTravelTimeService.swift",
        "ViewModels/RoutePlanningDraft.swift", "ViewModels/RoutePlanningViewModel.swift", "Utilities/RouteClock.swift",
        "Models/SpatialRouteArrangement.swift", "Services/RoutePlanning/SpatialRoutePlanner.swift", "ViewModels/SpatialRouteModel.swift",
        "Models/PilgrimagePlan.swift", "Models/PilgrimageSpot.swift", "Models/RoutePlanningSettings.swift",
        "Models/VisitLog.swift", "Models/PlanStatus.swift", "Models/AnitabiSourceKey.swift", "Models/AnitabiSpotCandidate.swift",
        "ViewModels/OngoingViewModel.swift", "ViewModels/PilgrimageCameraViewModel.swift", "Services/PlanStatusSaveService.swift",
        "Services/VisitLogSaveService.swift", "Services/PilgrimageStore.swift", "Services/PlanSaveService.swift", "Utilities/PlanMapLayout.swift",
        "Utilities/EditorAutosave.swift",
        "Services/PilgrimageDeleteService.swift", "Services/SpotSaveService.swift", "Services/FieldUpdate.swift",
        "Services/ImportedPlanSaveService.swift", "Services/BackupService.swift", "Utilities/SpotCoordinate.swift", "Utilities/CameraControls.swift",
        "Repositories/PilgrimageImportRepository.swift", "RemoteModels/AnitabiBangumiResponse.swift",
        "ViewModels/ImportPlanViewModel.swift", "ViewModels/AnitabiSpotPickerViewModel.swift", "Services/AnitabiAPIService.swift",
        "ViewModels/SpotMapPickerViewModel.swift", "Services/MapLocationService.swift", "Services/AppleMapsLinkService.swift", "Services/SpotPhotoEncoding.swift", "Services/VisitComparisonService.swift",
    ]
    tests = [
        "SpatialRouteTests.swift", "GroupedRoutePreviewTests.swift", "TransitScheduleTests.swift", "WalkingRoutingTests.swift", "ClusterPlannerTests.swift", "RoutePlanningTests.swift", "RoutePlanningViewModelTests.swift", "WalkingTravelTimeTests.swift",
        "OngoingTests.swift", "OngoingMigrationTests.swift", "BackupTests.swift", "VisitDataCleanupTests.swift",
        "PlanMapLayoutTests.swift", "VisitLogTests.swift", "VisitLogMigrationTests.swift",
        "PersistenceIntegrityTests.swift", "EditorAutosaveTests.swift", "CoordinateImportTests.swift", "DeletionMigrationTests.swift",
        "AnitabiImportTests.swift", "ImportSourceMigrationTests.swift", "AnitabiDetailsTests.swift", "AttributionMigrationTests.swift", "SpotNoteMigrationTests.swift", "SpotMapPickerTests.swift", "AppleMapsLinkTests.swift", "SpotPhotoTests.swift",
    ]
    with tempfile.TemporaryDirectory(prefix="SeichiTabiHostChecks-") as directory:
        workspace = Path(directory)
        (workspace / "Sources").mkdir()
        (workspace / "Tests").mkdir()
        for source in sources:
            shutil.copyfile(repository / "SeichiTabi" / source, workspace / "Sources" / Path(source).name)
        for test in tests:
            shutil.copyfile(repository / "SeichiTabiTests" / test, workspace / "Tests" / test)
        (workspace / "Package.swift").write_text('''// swift-tools-version: 6.0
import PackageDescription
let package = Package(
    name: "SeichiTabiHostChecks",
    platforms: [.macOS(.v15)],
    targets: [
        .target(name: "SeichiTabi", path: "Sources", swiftSettings: [
            .unsafeFlags(["-default-isolation", "MainActor"])
        ]),
        .testTarget(name: "SeichiTabiTests", dependencies: ["SeichiTabi"], path: "Tests")
    ],
    swiftLanguageModes: [.v5]
)
''')
        return subprocess.run([
            "swift", "test", "--package-path", str(workspace),
            "--scratch-path", str(workspace / "Build"),
        ], check=False).returncode


if __name__ == "__main__":
    raise SystemExit(main())
