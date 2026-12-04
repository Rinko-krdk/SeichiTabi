"""Paired analysis and isolated process resource measurements for the Swift benchmark."""
import argparse
from collections import defaultdict
import csv
import io
import json
from pathlib import Path
import re
import subprocess


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("executable", type=Path)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    rows = list(csv.DictReader(io.StringIO(subprocess.check_output([str(args.executable)], text=True))))
    cases = defaultdict(dict)
    for row in rows:
        cases[tuple(row[key] for key in ("fixture", "order", "budget", "penalty"))][row["algorithm"]] = row
    names = sorted({row["algorithm"] for row in rows})
    common = [case for case in cases.values() if all(row["feasible"] == "true" for row in case.values())]
    comparison = {}
    for name in names:
        own = [row for row in rows if row["algorithm"] == name]
        comparison[name] = {
            "feasible": sum(row["feasible"] == "true" for row in own),
            "runs": len(own),
            "exhausted": sum(row["exhausted"] == "true" for row in own),
            "recovered_vs_fixed": sum(case[name]["feasible"] == "true" and case["sequential"]["feasible"] != "true"
                                      for case in cases.values()),
            "lost_vs_fixed": sum(case[name]["feasible"] != "true" and case["sequential"]["feasible"] == "true"
                                 for case in cases.values()),
            "common_feasible_mean": {
                key: sum(float(case[name][key]) for case in common) / len(common)
                for key in ("walking", "diameter", "clusters", "transfers", "soft", "value", "objective", "microseconds")
            },
            "sparse_elements": sum(int(row["sparse_elements"]) for row in own),
            "dense_elements": sum(int(row["matrix_elements"]) for row in own),
            "sparse_row_requests_projected": sum(int(row["sparse_row_requests"]) for row in own),
            "prefilter_missing_walk_legs": sum(int(row["missed_walk_legs"]) for row in own),
            "refined_elements": sum(int(row["refined_elements"]) for row in own),
            "sparse_feasible": sum(row["sparse_feasible"] == "true" for row in own),
            "dense_feasible_sparse_lost": sum(row["feasible"] == "true" and row["sparse_feasible"] != "true" for row in own),
            "actual_api_requests": 0,
        }
    scales = []
    for n in (15, 20, 30, 50):
        for budget in (100, 1000, 5000):
            for scenario, name in ((scenario, name) for scenario in ("line", "windows")
                                   for name in ("sequential", "multiOrderSequential", "hierarchical")):
                process = subprocess.run(
                    ["/usr/bin/time", "-l", str(args.executable), "--scale", str(n), str(budget), name, scenario],
                    capture_output=True, text=True, check=True,
                )
                row = next(csv.DictReader(io.StringIO(process.stdout)))
                row["scenario"] = scenario
                for key, pattern in (
                    ("max_rss_bytes", r"(\d+)\s+maximum resident set size"),
                    ("peak_footprint_bytes", r"(\d+)\s+peak memory footprint"),
                ):
                    match = re.search(pattern, process.stderr)
                    row[key] = int(match[1]) if match else None
                scales.append(row)
    args.output.write_text(json.dumps({
        "common_feasible_cases": len(common), "case_count": len(cases),
        "comparison": comparison, "scalability": scales,
        "limitations": ["mock transit", "all selected spots retained", "process memory includes runtime",
                        "sparse request counts are projected, not live calls"],
    }, indent=2) + "\n")
    print(args.output)


if __name__ == "__main__":
    main()
