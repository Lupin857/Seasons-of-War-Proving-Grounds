"""Synthetic cases only. No access to runs or output directories."""
from collections import Counter
import json
from pathlib import Path
import tempfile
import unittest

from study import compare, impact_stats, summarize


def fixture(seed):
    # Each player sees two legal slots for one title twice. The first seat
    # initially declines, then buys. A second title is always illegal.
    winner = seed % 2
    scores = [10, 8] if winner == 0 else [8, 10]
    choices = [dict(phase="shop", seat=s, round=1, water=2, scores=[0, 0],
                    offers=["Wind Farm", "Wind Farm", "Brawler"], prices=[2, 2, 3],
                    legal=[True, True, False], action=a)
               for s in (0, 1) for a in (["pass"], ["buy", 1] if s == 0 else ["pass"])]
    return dict(seed=seed, seats=["hard", "hard"], budgets=[1, 1], goal=10, swap=False,
                rounds=2, winner=winner, scores=scores, fields=["Namak River", "The Ribs", "The Yard"],
                scoring=[dict(round=i, first=0, scores=score, water=[1, 1], fields=[])
                         for i, score in enumerate(([2, 1], scores), 1)],
                orders=[dict(round=1, seat=s, action=a, at=1) for s in (0, 1)
                        for a in ("Shop", "Mobilize", "Produce", "Shop")],
                purchases=[dict(seat=0, round=1, price=2, card="Wind Farm", at=1)],
                choices=choices, draft=[], battles=[], decisions=2, seconds=.1,
                costs=[dict(decisions=1, branches=2, samples=10, probes=4, unresolved=0, us=[100])]*2)


class StudyTest(unittest.TestCase):
    def run_rows(self, rows):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp)/"matches.jsonl"
            path.write_text("".join(json.dumps(r)+"\n" for r in rows), encoding="utf-8")
            return summarize(path)

    def test_clustered(self):
        # Exactly one buyer per game. Anticorrelated wins give variance 1/20,
        # twice the variance of treating buyers and passers as independent.
        result = impact_stats([(g, s, int(g%2 == s)) for g in range(20) for s in (0, 1)])
        self.assertEqual(result["impact_ci95_pp"], [-43.83, 43.83])
        self.assertEqual(result["paired"]["wins"], 10)
        self.assertEqual(result["paired"]["n"], 20)
        self.assertIsNone(impact_stats([(g, 0, 1) for g in range(20)])["impact_ci95_pp"])

    def test_thresholds_and_eligibility(self):
        for n in (19, 20, 49, 50):
            result = self.run_rows(fixture(i+1) for i in range(n))
            cards = {row["card"]: row for row in result["cards"]}
            self.assertEqual(cards["Brawler"]["eligible"], 0)
            farm = cards["Wind Farm"]
            self.assertEqual((farm["taken"], farm["passed"]), (n, n))
            self.assertEqual(farm["paired"]["n"], n)
            self.assertEqual(farm["impact_pp"] is None, n < 20)
            self.assertEqual(farm["impact_ci95_pp"] is None, n < 20)
            self.assertEqual(farm["pressure_pp"] is None, n < 50)
            self.assertEqual(result["strategies"]["water_engine"]["n"], n)
            self.assertEqual(result["margin"]["mean"], 2)
            self.assertEqual(result["battle_summary"]["battles"], 0)

    def test_paired_direction(self):
        sides = {(g, s): Counter(purchases=2, tier1=g*s, vp1=1-s)
                 for g in range(2) for s in range(2)}
        result = compare(sides, {0: 0, 1: 1}, "tier1")
        self.assertEqual((result["wins"], result["n"], result["ties"]), (1, 1, 1))
        self.assertEqual(result["by_r1_vp"]["behind"]["wins"], 1)
        self.assertEqual(result["equal_purchases"]["wins"], 1)

    def test_bad_records(self):
        with self.assertRaisesRegex(ValueError, "Duplicate"):
            self.run_rows([fixture(1), fixture(1)])
        row = fixture(1)
        row["choices"][1]["legal"][1] = False
        with self.assertRaisesRegex(ValueError, "Illegal selection"):
            self.run_rows([row])
        row = fixture(1)
        row["decisions"] += 1
        with self.assertRaisesRegex(ValueError, "Decision total"):
            self.run_rows([row])


if __name__ == "__main__":
    unittest.main()
