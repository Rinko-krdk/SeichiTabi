#!/usr/bin/env python3
"""Run the offline spatial-planner sensitivity benchmark. No routing requests."""
from pathlib import Path
import subprocess
import tempfile

folder = Path(__file__).resolve().parent
app = folder.parents[1] / "SeichiTabi"
routing = app / "Services" / "RoutePlanning"
sources = [
    routing / name for name in (
        "SpatialRoutePlanner.swift", "WalkingRouting.swift", "WalkingTravelTime.swift", "RoutePlanningProblem.swift"
    )
] + [
    app / "Models" / "SpatialRouteArrangement.swift",
    app / "Utilities" / "SpotCoordinate.swift",
    folder / "SpatialBenchmark.swift",
]

with tempfile.TemporaryDirectory(prefix="seichitabi-spatial-") as directory:
    binary = str(Path(directory) / "benchmark")
    subprocess.run(["xcrun", "swiftc", "-O", "-parse-as-library", *map(str, sources), "-o", binary], check=True)
    subprocess.run([binary], check=True)
