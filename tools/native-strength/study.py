"""Private native Map self-play analysis. Print only aggregate JSON.

Run with one immutable matches.jsonl containing one completed current Hard
match per independent seed. The importer owns legal exposure and Impact.
No inference here is adjusted for multiple comparisons or policy selection.
"""
import argparse
from collections import Counter, defaultdict
import json
from math import ceil, sqrt
from pathlib import Path
import sqlite3
import statistics
import sys

TOOLS = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(TOOLS))
import map_balance_insights as insights
from map_balance_patterns import interval


def rate(wins, n):
    ci = interval(wins, n)
    return dict(wins=wins, n=n, rate_pct=ci[0] if ci else None,
                ci95_pct=ci[1:] if ci else None)


def distribution(values):
    data = sorted(values)
    if not data:
        return None
    return dict(mean=round(statistics.mean(data), 3), median=statistics.median(data),
                p95=data[ceil(.95*len(data))-1], min=data[0], max=data[-1])


def impact_stats(outcomes):
    """Each row is (game, picked, won), already deduplicated per seat."""
    matches = defaultdict(list)
    wins, counts = [0, 0], [0, 0]
    for game, picked, won in outcomes:
        matches[game].append((picked, won))
        wins[picked] += won
        counts[picked] += 1
    paired = [sum(p*w for p, w in pair) for pair in matches.values()
              if len(pair) == 2 and sum(p for p, _ in pair) == 1]
    ci = None
    if min(counts) >= 20:
        means = [w/n for w, n in zip(wins, counts)]
        # Sandwich variance for a difference of ratios. Sum the two seats'
        # influence within game before squaring, as in map_balance_sensitivity.
        variance = sum(sum((2*p-1)*(w-means[p])/counts[p] for p, w in pair)**2
                       for pair in matches.values())
        edge = 100*(means[1]-means[0])
        if variance > 0:
            half = 196*sqrt(variance)
            ci = [round(edge-half, 2), round(edge+half, 2)]
    return dict(impact_ci95_pp=ci, paired=rate(sum(paired), len(paired)),
                eligible_matches=len(matches))


def compare(sides, winners, feature):
    """A match contributes once if one seat has strictly more of feature."""
    groups = defaultdict(list)
    for game, winner in winners.items():
        a, b = sides[game, 0], sides[game, 1]
        if a[feature] == b[feature]:
            continue
        seat = int(a[feature] < b[feature])
        if seat:
            a, b = b, a
        won = int(winner == seat)
        groups["all"].append(won)
        groups["ahead" if a["vp1"] > b["vp1"] else
               "behind" if a["vp1"] < b["vp1"] else "tied"].append(won)
        if a["purchases"] == b["purchases"]:
            groups["equal_purchases"].append(won)

    def result(k):
        return rate(sum(groups[k]), len(groups[k]))
    return dict(**result("all"), ties=len(winners)-len(groups["all"]),
                nonzero_seats=sum(s[feature] > 0 for s in sides.values()),
                total=sum(s[feature] for s in sides.values()),
                equal_purchases=result("equal_purchases"),
                by_r1_vp={k: result(k) for k in ("behind", "tied", "ahead")})


def strategies(db, catalog):
    winners = dict(db.execute("SELECT game,winner FROM games"))
    sides = {(g, s): Counter() for g in winners for s in (0, 1)}
    for g, s, r, title, price in db.execute(
            "SELECT game,seat,round,card,price FROM purchases WHERE phase='shop' AND round<=2"):
        side, card = sides[g, s], catalog[title]
        side["purchases"] += 1
        side["purchases_excluding_bonus"] += int(r > 0)
        side["spend"] += price
        side[card["kind"]] += 1
        if card["kind"] == "unit":
            side["tier"+str(card["cost"])] += 1
        if title in ("Wind Farm", "Moisture Harvester"):
            side["water_engine"] += 1
    for g, s, r, vp, water in db.execute(
            "SELECT game,seat,round,vp,water FROM scoring WHERE round<=2"):
        sides[g, s]["vp"+str(r)] = vp
        sides[g, s]["stock"+str(r)] = water
    for g, s, r in db.execute("SELECT game,attacker,round FROM battles WHERE round<=2"):
        sides[g, s]["attack2"] += 1
        sides[g, s]["attack1"] += int(r == 1)
    openings = defaultdict(list)
    for g, s, action in db.execute("SELECT game,seat,action FROM orders WHERE round=1 ORDER BY game,seq"):
        openings[g, s].append(action)
        sides[g, s][action.lower()+"1"] += 1
    for key, side in sides.items():
        if len(openings[key]) != 4 or "vp2" not in side:
            raise ValueError("Incomplete opening orders or scoring")
        side["first_"+openings[key][0].lower()] = 1
        for tier in ("tier1", "tier2", "tier3"):
            side["only_"+tier] = int(side["unit"] >= 2 and side[tier] == side["unit"])
    features = ("purchases purchases_excluding_bonus spend support gear unit tier1 tier2 tier3 "
                "only_tier1 only_tier2 only_tier3 water_engine stock1 stock2 attack1 attack2 "
                "vp1 vp2 shop1 produce1 mobilize1 first_shop first_produce first_mobilize").split()
    counts = Counter("/".join(v) for v in openings.values())
    return dict(strategies={k: compare(sides, winners, k) for k in features},
                openings=[dict(sequence=k, sides=v) for k, v in counts.most_common()])


def timing(path, games):
    durations, micros, totals = [], [], Counter()
    with path.open(encoding="utf-8-sig") as stream:
        for line in stream:
            row = json.loads(line)
            if row["goal"] != 10 or row["seats"] != ["hard", "hard"] or row["budgets"] != [1, 1]:
                raise ValueError("Expected 10 VP Hard self-play at default budgets")
            costs = row["costs"]
            if len(costs) != 2 or sum(c["decisions"] for c in costs) != row["decisions"]:
                raise ValueError("Decision total mismatch")
            for c in costs:
                if len(c["us"]) != c["decisions"]:
                    raise ValueError("Timing count mismatch")
                micros.extend(c["us"])
                for k in ("decisions", "samples", "probes", "unresolved", "branches"):
                    totals[k] += c[k]
            durations.append(row["seconds"])
    if len(durations) != games:
        raise ValueError("Input changed during analysis")
    return dict(totals, match_seconds=distribution(durations), decision_us=distribution(micros))


def summarize(path):
    catalog = {c["name"]: c for c in json.loads(
        (TOOLS.parent/"godot/map_catalog.json").read_text(encoding="utf-8"))["cards"]}
    db = sqlite3.connect(":memory:")
    try:
        insights.load(db, path)
        out = insights.summary(db)
        if out["games"] != out["seeds"] or out["telemetry"] != "legal":
            raise ValueError("Require unique independent seeds and legal telemetry")
        out["timing"] = timing(path, out["games"])
        out["seat0"] = rate(out["seat0_wins"], out["games"])
        out["first_starter"] = rate(*db.execute(
            "SELECT sum(winner=first),count(*) FROM games JOIN scoring USING(game) "
            "WHERE round=1 AND seat=0").fetchone())
        out["rounds"] = distribution([r[0] for r in db.execute("SELECT rounds FROM games")])
        margins = [r[0] for r in db.execute("SELECT max(vp)-min(vp) FROM players GROUP BY game")]
        out["margin"] = dict(distribution(margins), histogram=dict(sorted(Counter(margins).items())))
        out.update(strategies(db, catalog))
        cards = defaultdict(list)
        for phase, card, game, picked, won in db.execute(
                "SELECT phase,card,game,picked,won FROM card_outcomes"):
            cards[phase, card].append((game, picked, won))
        for row in out["cards"]:
            title = row["card"]
            row.update(kind=catalog[title]["kind"], cost=catalog[title]["cost"],
                       **impact_stats(cards[row["phase"], title]))
        out["purchases"] = db.execute("SELECT count(*) FROM purchases WHERE phase='shop'").fetchone()[0]
        def battle_counts(group):
            return [dict(r) for r in db.execute(
                f"SELECT {group},count(*) battles,sum(winner=attacker) attacker_wins,"
                "sum(winner<0) draws,sum(winner>=0 AND winner!=attacker) defender_wins "
                f"FROM battles JOIN fields USING(game,pos) GROUP BY {group} ORDER BY {group}")]
        out["battlefield"] = battle_counts("field")
        out["battle_rounds"] = battle_counts("round")
        out["battle_summary"] = {k: sum(r[k] for r in out["battlefield"])
                                 for k in ("battles", "attacker_wins", "defender_wins", "draws")}
        out["methods"] = dict(
            strategies="Higher feature wins, one comparison per unequal match. Shop buys through R2 include R0 bonuses, exclude free draft. Only-tier requires >=2 unit buys. attack1 is R1, attack2 cumulative through R2. stock is remaining Water. water_engine counts Wind Farm and Moisture Harvester.",
            paired="Both seats eligible in the phase and only one took the card. Count that seat's wins.",
            uncertainty="Wilson 95% for match proportions. Approximate normal Impact intervals in pp using match-clustered influences, null for insufficient or zero variance. Exploratory, no multiplicity correction or causal inference.",
            timing="Per-match elapsed seconds and per-decision Session.step microseconds. Unresolved counts root simulations only.")
        return out
    finally:
        db.close()


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("matches", type=Path)
    print(json.dumps(summarize(parser.parse_args().matches), separators=(",", ":"), allow_nan=False))
