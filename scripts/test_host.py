#!/usr/bin/env python3
"""Run platform-independent business checks on macOS, without Simulator.

Copies unchanged project sources into a disposable Swift package. This checks
SwiftData on macOS; iOS runtime behavior and UI still require developer testing.
"""

import argparse
from pathlib import Path
import shutil
import subprocess
import tempfile

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--filter",
        action="append",
        default=[],
        metavar="REGEX",
        help="Run tests matching a Swift test filter (repeat to match multiple filters).",
    )
    arguments = parser.parse_args()
    repository = Path(__file__).resolve().parents[1]
    sources = [
        "Services/RoutePlanning/RouteMapLink.swift", "Services/RoutePlanning/ValhallaMatrix.swift", "Services/RoutePlanning/WalkingRouting.swift", "Services/RoutePlanning/WalkingHTTPClient.swift",
        "Services/RoutePlanning/ValhallaWalkingProvider.swift", "Models/SpatialRouteArrangement.swift", "Services/RoutePlanning/SpatialRoutePlanner.swift", "ViewModels/SpatialRouteModel.swift",
        "Models/PilgrimagePlan.swift", "Models/PilgrimageSpot.swift", "Models/RoutePlanningSettings.swift",
        "Models/VisitLog.swift", "Models/PlanStatus.swift", "Models/AnitabiSourceKey.swift", "Models/AnitabiSpotCandidate.swift",
        "ViewModels/OngoingViewModel.swift", "Services/PlanStatusSaveService.swift",
        "Services/VisitLogSaveService.swift", "Services/PilgrimageStore.swift", "Services/PlanSaveService.swift", "Utilities/PlanMapLayout.swift",
        "Utilities/AppProject.swift", "Utilities/EditorAutosave.swift",
        "Services/PilgrimageDeleteService.swift", "Services/SpotSaveService.swift", "Services/FieldUpdate.swift",
        "Services/BackupService.swift", "Utilities/SpotCoordinate.swift",
        "RemoteModels/AnitabiBangumiResponse.swift",
        "ViewModels/AnitabiSpotPickerViewModel.swift", "Services/AnitabiAPIService.swift",
        "Services/AppleMapsLinkService.swift", "Services/SpotPhotoEncoding.swift",
        "RemoteModels/AtlasCatalogue.swift", "Services/AtlasCatalogueStore.swift", "Services/AnitabiAtlasClient.swift",
        "Utilities/AtlasViewport.swift", "ViewModels/AtlasViewModel.swift",
        "Services/AtlasLocalMedia.swift", "Services/AtlasWorkCovers.swift", "Services/AtlasPublicScreenshots.swift", "Utilities/AtlasNearbyLocation.swift", "Services/AtlasFavorites.swift", "Utilities/AtlasPlaceActions.swift",
    ]
    tests = [
        "SpatialRouteTests.swift", "ValhallaMatrixTests.swift", "RouteMapLinkTests.swift", "WalkingRoutingTests.swift", "OngoingTests.swift", "OngoingMigrationTests.swift", "BackupTests.swift", "VisitDataCleanupTests.swift",
        "PlanMapLayoutTests.swift", "VisitLogTests.swift", "VisitLogMigrationTests.swift",
        "PersistenceIntegrityTests.swift", "EditorAutosaveTests.swift", "CoordinateImportTests.swift", "DeletionMigrationTests.swift",
        "AtlasCatalogueTests.swift", "AtlasPlaceCardTests.swift",
        "ImportSourceMigrationTests.swift", "AnitabiDetailsTests.swift", "AttributionMigrationTests.swift", "SpotNoteMigrationTests.swift", "AppleMapsLinkTests.swift", "SpotPhotoTests.swift",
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
        command = [
            "swift", "test", "--package-path", str(workspace),
            "--scratch-path", str(workspace / "Build"),
        ]
        for test_filter in arguments.filter:
            command.extend(["--filter", test_filter])
        return subprocess.run(command, check=False).returncode


if __name__ == "__main__":
    raise SystemExit(main())
