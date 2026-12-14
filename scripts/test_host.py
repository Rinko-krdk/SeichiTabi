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
        "Models/Guide.swift", "Models/GuidePlace.swift", "Models/SavedPlace.swift",
        "Models/VisitLog.swift", "Models/AnitabiSourceKey.swift",
        "Services/AppStore.swift", "Services/AtlasFavoritesImporter.swift",
        "Services/SavedPlaceService.swift", "Services/GuideService.swift", "Services/BackupService.swift",
        "Services/VisitCheckInPolicy.swift",
        "Services/FieldUpdate.swift", "Services/SpotPhotoEncoding.swift", "Services/AppleMapsLinkService.swift",
        "Utilities/PlaceMapLayout.swift", "Utilities/SpotCoordinate.swift",
        "Utilities/EditorAutosave.swift", "Utilities/AppProject.swift",
        "Utilities/MapDirections.swift",
        "Utilities/DistanceText.swift",
        "Utilities/RecentWorkSearches.swift",
        "Utilities/ComparePhotosState.swift", "Utilities/ComparisonImageData.swift", "Utilities/ComparisonShareImage.swift",
        "RemoteModels/AnitabiBangumiResponse.swift",
        "RemoteModels/AtlasCatalogue.swift", "Services/AtlasCatalogueStore.swift", "Services/AnitabiAtlasClient.swift",
        "Utilities/AtlasViewport.swift", "ViewModels/AtlasViewModel.swift",
        "Services/AtlasLocalMedia.swift", "Services/AtlasWorkCovers.swift", "Services/AtlasPublicScreenshots.swift",
        "Services/AnitabiAPIService.swift", "Utilities/AtlasPlaceActions.swift",
    ]
    tests = [
        "SavedPlaceTests.swift", "GuideTests.swift", "VisitLogTests.swift", "VisitCheckInTests.swift", "BackupTests.swift",
        "AtlasFavoritesImportTests.swift", "AtlasCatalogueTests.swift", "AtlasPlaceCardTests.swift",
        "AppleMapsLinkTests.swift", "CoordinateImportTests.swift", "EditorAutosaveTests.swift",
        "PlaceMapLayoutTests.swift", "SpotPhotoTests.swift", "AnitabiDetailsTests.swift",
        "MapDirectionsTests.swift",
        "DistanceTextTests.swift",
        "RecentWorkSearchesTests.swift",
        "ComparePhotosStateTests.swift", "ComparisonImageDataTests.swift",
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
