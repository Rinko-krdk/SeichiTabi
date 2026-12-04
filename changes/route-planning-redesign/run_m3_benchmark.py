"""Compile and run the provider-independent M3 synthetic benchmark (no network)."""
import argparse
import json
from pathlib import Path
import subprocess
import tempfile


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    root = Path(__file__).resolve().parents[2]
    names = ["RoutePlanningProblem", "RouteEvaluator", "WalkingTravelTime", "WalkingRouting",
             "TransitRouting", "TransitCostBroker", "SimulatedTransitProvider",
             "GlobalScheduleEvaluator", "TransitSchedulePipeline"]
    with tempfile.TemporaryDirectory(prefix="SeichiTabiM3-") as directory:
        executable = Path(directory) / "benchmark"
        subprocess.run(["xcrun", "swiftc", "-O", "-parse-as-library", "-module-cache-path", directory + "/modules",
                        str(root / "SeichiTabi/Utilities/SpotCoordinate.swift"),
                        *[str(root / "SeichiTabi/Services/RoutePlanning" / (name + ".swift")) for name in names],
                        str(Path(__file__).with_name("M3Benchmark.swift")), "-o", str(executable)], check=True)
        result = subprocess.check_output([str(executable)], text=True)
        args.output.write_text(json.dumps(json.loads(result), indent=2) + "\n")
    print(args.output)


if __name__ == "__main__":
    main()
