"""Compile the M2 pipeline and run mocked comparisons, or an explicit small live probe."""
import argparse
import json
from pathlib import Path
import subprocess
import tempfile


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--live", action="store_true", help="Send at most eight rate-limited public Valhalla requests")
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    root = Path(__file__).resolve().parents[2]
    names = ["RoutePlanningProblem", "RouteEvaluator", "ClusterPlanner", "WalkingTravelTime",
             "WalkingRouting", "WalkingTravelTimeService", "WalkingHTTPClient",
             "ValhallaWalkingProvider", "WalkingClusterPipeline"]
    with tempfile.TemporaryDirectory(prefix="SeichiTabiM2-") as directory:
        binary = Path(directory) / "benchmark"
        subprocess.run(["xcrun", "swiftc", "-O", "-parse-as-library", "-module-cache-path", directory + "/modules",
                        str(root / "SeichiTabi/Utilities/SpotCoordinate.swift"),
                        *[str(root / "SeichiTabi/Services/RoutePlanning" / (name + ".swift")) for name in names],
                        str(Path(__file__).with_name("M2Benchmark.swift")), "-o", str(binary)], check=True)
        output = subprocess.check_output([str(binary)] + (["--live"] if args.live else []), text=True)
        args.output.write_text(json.dumps(json.loads(output), ensure_ascii=False, indent=2) + "\n")
    print(args.output)


if __name__ == "__main__":
    main()
