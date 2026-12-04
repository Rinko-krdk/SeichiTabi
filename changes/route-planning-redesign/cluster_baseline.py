"""Offline clustering comparison. Transfer times are deterministic mock data."""
import argparse
from collections import Counter
from dataclasses import dataclass
from itertools import pairwise, permutations, product
import json
from random import Random
from time import perf_counter_ns


@dataclass(frozen=True)
class Fixture:
    walk: list
    windows: dict
    deadline: int = 180
    headway: int = 15


@dataclass(frozen=True)
class Settings:
    max_leg: int
    max_cluster_walk: int
    transfer_penalty: float
    soft_weight: float


@dataclass(frozen=True)
class Result:
    groups: tuple
    violations: tuple
    walking: int
    transit: int
    soft_minutes: int
    transfers: int
    finish: int | None
    visited_on_time: int
    max_diameter: int
    unavailable_pairs: int
    score: float

    @property
    def rank(self):
        return len(self.violations), self.score, self.finish or 0, self.groups


def walking_legs(group, fixture):
    return [fixture.walk[a][b] for a, b in pairwise(group)]


def can_walk(group, fixture, settings):
    legs = walking_legs(group, fixture)
    return (all(leg is not None and leg <= settings.max_leg for leg in legs)
            and sum(legs) <= settings.max_cluster_walk)


def estimate_transfer(fixture, origin, destination, departure):
    # Mock transit is independent of whether the walking connection exists.
    walking = fixture.walk[origin][destination]
    ride = 22 if walking is None else max(5, (walking + 1) // 2)
    access = egress = 2
    return (-(departure + access)) % fixture.headway + ride, access + egress


def assess(groups, fixture, settings):
    clock = walking = transit = soft = diameter = unavailable = visited = 0
    violations = []
    previous = None
    for group in groups:
        if previous is not None:
            waiting_and_riding, connection_walk = estimate_transfer(fixture, previous, group[0], clock)
            clock += waiting_and_riding + connection_walk
            transit += waiting_and_riding
            walking += connection_walk
        legs = walking_legs(group, fixture)
        group_walk = sum(leg for leg in legs if leg is not None)
        if None in legs:
            violations.append("unreachable walking leg")
        if any(leg is not None and leg > settings.max_leg for leg in legs):
            violations.append("maximum walking leg")
        if group_walk > settings.max_cluster_walk:
            violations.append("maximum cluster walking budget")
        pairs = [fixture.walk[a][b] for a in group for b in group if a != b]
        group_diameter = max((cost for cost in pairs if cost is not None), default=0)
        diameter = max(diameter, group_diameter)
        unavailable += pairs.count(None)
        start = clock
        for index, spot in enumerate(group):
            if index and legs[index - 1] is None:
                return Result(groups, tuple(violations), walking, transit, soft, len(groups)-1,
                              None, visited, diameter, unavailable, float("inf"))
            if index:
                clock += legs[index - 1]
                walking += legs[index - 1]
            opens, closes = fixture.windows.get(spot, (0, None))
            clock = max(clock, opens) + 10
            if closes is not None and clock > closes:
                violations.append(f"mandatory time window for {spot + 1}")
            else:
                visited += 1
        soft += max(0, group_walk - 30) + max(0, group_diameter - 25) + max(0, clock - start - 60)
        previous = group[-1]
    if clock > fixture.deadline:
        violations.append("overall deadline")
    transfers = len(groups) - 1
    # All components are expressed in equivalent minutes on a common 30-minute scale.
    # Each boundary contributes exactly one transfer penalty in this experiment.
    score = (walking + transit + settings.transfer_penalty * transfers + settings.soft_weight * soft) / 30
    return Result(groups, tuple(violations), walking, transit, soft, transfers, clock, visited,
                  diameter, unavailable, score)


def partitions(order):
    for cuts in product((False, True), repeat=len(order) - 1):
        bounds = [0, *(i + 1 for i, cut in enumerate(cuts) if cut), len(order)]
        yield tuple(order[a:b] for a, b in pairwise(bounds))


def sequential_exact(order, fixture, settings):
    return min((assess(groups, fixture, settings) for groups in partitions(order)),
               key=lambda result: result.rank)


def adjacent_greedy(order, fixture, settings):
    groups = tuple((spot,) for spot in order)
    best = assess(groups, fixture, settings)
    while len(groups) > 1:
        candidates = []
        for i, (left, right) in enumerate(pairwise(groups)):
            if can_walk(left + right, fixture, settings):
                candidate = groups[:i] + (left + right,) + groups[i + 2:]
                candidates.append(assess(candidate, fixture, settings))
        if not candidates:
            break
        step = min(candidates, key=lambda result: result.rank)
        groups = step.groups
        best = min(best, step, key=lambda result: result.rank)
    return best


def best_layout(membership, fixture, settings):
    orders = [
        tuple(order for order in permutations(group) if can_walk(order, fixture, settings))
        for group in membership
    ]
    if any(not choices for choices in orders):
        return None
    return min(
        (assess(groups, fixture, settings)
         for order in permutations(orders) for groups in product(*order)),
        key=lambda result: result.rank,
    )


def hierarchical(order, fixture, settings):
    # The dendrogram is greedy. Evaluate possible orders at each explored grouping.
    groups = tuple((spot,) for spot in sorted(order))
    best = best_layout(groups, fixture, settings)
    while len(groups) > 1:
        candidates = []
        for a, b in ((a, b) for a in range(len(groups)) for b in range(a + 1, len(groups))):
            others = tuple(group for i, group in enumerate(groups) if i not in (a, b))
            membership = tuple(sorted(others + (tuple(sorted(groups[a] + groups[b])),)))
            result = best_layout(membership, fixture, settings)
            if result is not None:
                candidates.append((result.rank, membership, result))
        if not candidates:
            break
        _, groups, step = min(candidates, key=lambda candidate: candidate[:2])
        best = min(best, step, key=lambda result: result.rank)
    return best


def from_line(positions):
    return [[abs(a - b) for b in positions] for a in positions]


FIXTURES = {
    "compact": from_line([0, 3, 7, 11]),
    "street_chain": from_line([0, 12, 22, 32, 44]),
    "separate_areas": from_line([0, 4, 9, 27, 33]),
    "barrier": [[0, 4, 25, 29], [4, 0, 22, 26], [27, 24, 0, 5], [29, 26, 6, 0]],
    "sparse_rural": from_line([0, 33, 65, 93]),
    "isolated": [[0, 7, None], [8, 0, None], [None, None, 0]],
    "kamakura": [[0, 11, 15, 23, 72], [10, 0, 7, 15, 64], [14, 7, 0, 9, 58], [22, 16, 9, 0, 54], [69, 61, 55, 51, 0]],
    "numazu": [[0, 29, 102, 167, 166], [30, 0, 87, 152, 151], [101, 85, 0, 67, 66], [169, 154, 69, 0, 8], [167, 152, 68, 7, 0]],
}


def scenario_fixtures():
    scenarios = {name: Fixture(matrix, {}, deadline=300) for name, matrix in FIXTURES.items()}
    scenarios.update({
        "asymmetric": Fixture([[0, 6, 16, 25], [15, 0, 7, 15], [22, 12, 0, 8], [31, 24, 14, 0]], {}),
        "mixed_density": Fixture(from_line([0, 3, 6, 26, 41]), {}),
        "conflicting_windows": Fixture(from_line([0, 4, 18, 23]), {0: (50, 75), 2: (0, 22)}, deadline=95),
        "impossible_windows": Fixture(from_line([0, 12, 24]), {0: (0, 10), 2: (0, 10)}, deadline=60),
    })
    return scenarios


METHODS = {"greedy": adjacent_greedy, "exact_sequential": sequential_exact, "hierarchical": hierarchical}


def run_benchmark(seed, shuffle_count, configurations, detailed):
    random = Random(seed)
    stats = {}
    for name, fixture in scenario_fixtures().items():
        order = tuple(range(len(fixture.walk)))
        orders = [order] + [tuple(random.sample(order, len(order))) for _ in range(shuffle_count)]
        for settings in configurations:
            for sequence in orders:
                results = {}
                for method, solve in METHODS.items():
                    began = perf_counter_ns()
                    result = solve(sequence, fixture, settings)
                    elapsed_us = (perf_counter_ns() - began) / 1_000
                    flattened = tuple(spot for group in result.groups for spot in group)
                    assert len(flattened) == len(order) and set(flattened) == set(order)
                    if method != "hierarchical":
                        assert flattened == sequence
                    results[method] = result
                    counts = stats.setdefault((method, settings), Counter())
                    counts["runs"] += 1
                    counts["feasible"] += not result.violations
                    counts["infeasible"] += bool(result.violations)
                    counts["execution_us"] += elapsed_us
                    if not result.violations:
                        counts["walking_minutes"] += result.walking
                        counts["transit_minutes"] += result.transit
                        counts["soft_minutes"] += result.soft_minutes
                        counts["transfer_count"] += result.transfers
                        counts["cluster_count"] += len(result.groups)
                        counts["maximum_diameter_minutes"] = max(counts["maximum_diameter_minutes"], result.max_diameter)
                        counts["visited_on_time"] += result.visited_on_time
                    if detailed:
                        print(json.dumps({
                            "fixture": name, "input": sequence, "method": method, "settings": vars(settings),
                            "result": vars(result) | {"score": result.score if result.finish is not None else None},
                            "compute_us": elapsed_us, "network_requests": 0,
                        }))
                assert results["exact_sequential"].rank <= results["greedy"].rank
                # With canonical IDs, the unrestricted hierarchy is invariant to input order.
                if sequence == order:
                    canonical = results["hierarchical"]
                assert results["hierarchical"] == canonical
    return [
        {"method": method, "settings": vars(settings), "metrics": dict(counts), "network_requests": 0}
        for (method, settings), counts in stats.items()
    ]


def self_test():
    settings = Settings(12, 30, 12, 1)
    fixtures = scenario_fixtures()
    impossible = fixtures["impossible_windows"]
    assert hierarchical((0, 1, 2), impossible, settings).violations
    deadline = assess(((0,),), Fixture([[0]], {}, deadline=9), settings)
    assert deadline.violations == ("overall deadline",)
    conflicts = fixtures["conflicting_windows"]
    assert sequential_exact((0, 1, 2, 3), conflicts, settings).violations
    assert not hierarchical((0, 1, 2, 3), conflicts, settings).violations
    bridge = Fixture([[0, 8, 17], [8, 0, 9], [17, 9, 0]], {})
    assert can_walk((0, 1, 2), bridge, settings)
    assert not can_walk((0, 2), bridge, settings)
    assert assess(((0, 2), (1,)), fixtures["isolated"], settings).finish is None
    assert can_walk((0, 1), fixtures["asymmetric"], settings)
    assert not can_walk((1, 0), fixtures["asymmetric"], settings)
    assert estimate_transfer(conflicts, 0, 1, 13)[0] < estimate_transfer(conflicts, 0, 1, 14)[0]
    soft = assess(((0, 1, 2, 3, 4),), fixtures["street_chain"], Settings(15, 60, 12, 1))
    assert soft.soft_minutes > 0 and not soft.violations
    assert sum(1 for _ in partitions((0, 1, 2, 3, 4))) == 16


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--seed", type=int, default=42)
    parser.add_argument("--shuffles", type=int, default=3)
    parser.add_argument("--budgets", nargs="+", default=["12:30", "15:45", "25:60"], metavar="LEG:CLUSTER")
    parser.add_argument("--transfer-penalties", nargs="+", type=float, default=[0, 12, 24])
    parser.add_argument("--soft-weights", nargs="+", type=float, default=[0.5, 1.0])
    parser.add_argument("--detail", action="store_true")
    args = parser.parse_args()
    try:
        budgets = [tuple(map(int, budget.split(":"))) for budget in args.budgets]
        if (any(len(budget) != 2 or min(budget) <= 0 for budget in budgets) or args.shuffles < 0
            or any(not 0 <= number < float("inf") for number in args.soft_weights + args.transfer_penalties)):
            raise ValueError
    except ValueError:
        parser.error("budgets must be positive pairs, and weights, penalties and shuffles must be nonnegative")
    configurations = [Settings(*budget, penalty, weight) for budget, penalty, weight
                      in product(budgets, args.transfer_penalties, args.soft_weights)]
    self_test()
    summaries = run_benchmark(args.seed, args.shuffles, configurations, args.detail)
    print(json.dumps({"seed": args.seed, "shuffles_per_fixture": args.shuffles,
                      "fixture_count": len(scenario_fixtures()), "summary": summaries}, indent=2))


if __name__ == "__main__":
    main()
