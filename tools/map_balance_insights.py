"""Index a single Map balance run. JSON summary on stdout, optional queryable DB.

python tools/map_balance_insights.py RUN/matches.jsonl --db RUN/insights.sqlite
Use matches.jsonl, never pairs.jsonl. One run must have a fixed rules manifest,
bot matchup, goal, search budget and telemetry format. All indices are zero-based.
"""
import argparse
import json
import sqlite3
from pathlib import Path


SCHEMA = """
CREATE TABLE games(game INTEGER PRIMARY KEY, seed INT, goal INT,
    rounds INT, winner INT, swapped INT, telemetry TEXT);
CREATE TABLE players(game INT, seat INT, bot TEXT, budget INT, vp INT, won INT, PRIMARY KEY(game,seat));
CREATE TABLE fields(game INT, pos INT, field TEXT, PRIMARY KEY(game,pos));
CREATE TABLE scoring(game INT, round INT, seat INT, first INT, vp INT, water INT,
    PRIMARY KEY(game,round,seat));
CREATE TABLE awards(game INT, round INT, pos INT, seat INT, points INT, PRIMARY KEY(game,round,pos));
CREATE TABLE orders(game INT, seq INT, round INT, seat INT, action TEXT, pos INT, PRIMARY KEY(game,seq));
CREATE TABLE battles(game INT, battle INT, round INT, pos INT, attacker INT, winner INT,
    PRIMARY KEY(game,battle));
CREATE TABLE fighters(game INT, battle INT, seat INT, rank INT, card TEXT, unit_id INT, might INT,
    shield INT, PRIMARY KEY(game,battle,seat,rank));
CREATE TABLE gear(game INT, battle INT, seat INT, rank INT, slot INT, card TEXT,
    PRIMARY KEY(game,battle,seat,rank,slot));
CREATE TABLE purchases(game INT, seq INT, seat INT, phase TEXT, round INT, card TEXT, price INT,
    pos INT, PRIMARY KEY(game,seq));
CREATE TABLE choices(game INT, choice INT, seat INT, phase TEXT, round INT, water INT,
    lead INT, action TEXT, pick INT, PRIMARY KEY(game,choice));
CREATE TABLE offers(game INT, choice INT, slot INT, card TEXT, price INT, legal INT,
    PRIMARY KEY(game,choice,slot));
CREATE INDEX offered_card ON offers(card, game);
CREATE INDEX acquired_card ON purchases(phase, card, game, seat);

-- Prices alone cannot tell us if a buy slot is still available. NULL is unknown.
CREATE VIEW exposures AS
SELECT c.*, o.slot, o.card, o.price, o.legal, coalesce(c.pick=o.slot,0) AS picked,
       CASE WHEN lead>0 THEN 'ahead' WHEN lead<0 THEN 'behind' ELSE 'tied' END AS position,
       p.won
FROM offers o JOIN choices c USING(game,choice) JOIN players p USING(game,seat);
-- A repeated offer, duplicate copy or later purchase must not count as another army.
-- Draft picks and shop purchases are distinct decisions, reported separately.
CREATE VIEW card_outcomes AS
SELECT game, seat, phase, card, picked, won, round, position FROM (
    SELECT *, row_number() OVER (PARTITION BY game,seat,phase,card
                                 ORDER BY picked DESC,choice,slot) AS priority
    FROM exposures WHERE legal=1
) WHERE priority=1;
"""


def ingest(db, game, r, bots):
    if (r.get("error") or r["winner"] not in (0, 1) or len(r["scoring"]) != r["rounds"]
            or r["scoring"][-1]["scores"] != r["scores"]
            or r["scores"][r["winner"]] < r["goal"]
            or r["scores"][r["winner"]] <= r["scores"][1-r["winner"]]):
        raise ValueError(f"Incomplete game on line {game}")
    choices = r.get("choices", [])
    mode = "none" if not choices else "legal" if "legal" in choices[0] else "visible"
    db.execute("INSERT INTO games VALUES(?,?,?,?,?,?,?)",
               (game, r["seed"], r["goal"], r["rounds"], r["winner"], r["swap"], mode))
    for seat, (bot, budget) in enumerate(bots):
        db.execute("INSERT INTO players VALUES(?,?,?,?,?,?)",
                   (game, seat, bot, budget, r["scores"][seat], r["winner"] == seat))
    for pos, name in enumerate(r["fields"]):
        db.execute("INSERT INTO fields VALUES(?,?,?)", (game, pos, name))
    for s in r["scoring"]:
        for seat in range(2):
            db.execute("INSERT INTO scoring VALUES(?,?,?,?,?,?)",
                       (game, s["round"], seat, s.get("first"), s["scores"][seat], s["water"][seat]))
        for a in s["fields"]:
            db.execute("INSERT INTO awards VALUES(?,?,?,?,?)",
                       (game, s["round"], a["at"], a["seat"], a["points"]))
    for i, o in enumerate(r["orders"]):
        db.execute("INSERT INTO orders VALUES(?,?,?,?,?,?)",
                   (game, i, o["round"], o["seat"], o["action"], o["at"]))
    formations = [a[2] for a in r.get("actions", []) if a[1] == "formation"]
    if "actions" in r and len(formations) != len(r["battles"]):
        raise ValueError(f"Formation trace mismatch on line {game}")
    for i, b in enumerate(r["battles"]):
        db.execute("INSERT INTO battles VALUES(?,?,?,?,?,?)",
                   (game, i, b["round"], b["at"], b["attacker"], b["winner"]))
        for seat, army in enumerate(formations[i] if formations else []):
            for rank, unit in enumerate(army):
                db.execute("INSERT INTO fighters VALUES(?,?,?,?,?,?,?,?)",
                           (game, i, seat, rank, unit["name"], unit["map_id"], unit["arm"], unit["sh"]))
                items = [unit.get("gear")] + unit.get("extra_gear", [])
                for slot, card in enumerate(items):
                    if card:
                        db.execute("INSERT INTO gear VALUES(?,?,?,?,?,?)", (game, i, seat, rank, slot, card))
    expected, observed = [], []
    for phase, key in (("draft", "draft"), ("shop", "purchases")):
        for i, buy in enumerate(r[key]):
            db.execute("INSERT INTO purchases VALUES(?,?,?,?,?,?,?,?)",
                       (game, len(expected), buy["seat"], phase, buy.get("round", 0),
                        buy["card"], buy.get("price"), buy.get("at")))
            expected.append((phase, buy["seat"], buy["card"]))
    for i, c in enumerate(choices):
        seat, action, cards = c["seat"], c["action"], c["offers"]
        if ("legal" in c) != (mode == "legal") or ("legal" in c and
                (len(c["legal"]) != len(cards) or any(type(x) is not bool for x in c["legal"]))):
            raise ValueError(f"Inconsistent legality flags on line {game}, choice {i}")
        pick = action[1] if action[0] in ("buy", "draft") else None
        lead = c["scores"][seat] - c["scores"][1-seat]
        db.execute("INSERT INTO choices VALUES(?,?,?,?,?,?,?,?,?)",
                   (game, i, seat, c["phase"], c["round"], c["water"], lead, action[0], pick))
        for slot, card in enumerate(cards):
            price = c["prices"][slot] if c["prices"] else None
            legal = c["legal"][slot] if mode == "legal" else None
            if slot == pick:
                if legal is False:
                    raise ValueError(f"Illegal selection on line {game}, choice {i}")
                observed.append((c["phase"], seat, card))
            db.execute("INSERT INTO offers VALUES(?,?,?,?,?,?)", (game, i, slot, card, price, legal))
    if choices and sorted(observed) != sorted(expected):
        raise ValueError(f"Choice and purchase traces disagree on line {game}")
    return mode


def load(db, source):
    db.row_factory = sqlite3.Row
    db.executescript(SCHEMA)
    seen, settings = set(), set()
    with db, source.open(encoding="utf-8-sig") as lines:
        for n, line in enumerate(lines, 1):
            r = json.loads(line)
            budgets = r.get("budgets", [r.get("budget")] * 2)
            if len(budgets) != 2 or len(r["seats"]) != 2:
                raise ValueError(f"Expected two seats on line {n}")
            bots = tuple(zip(r["seats"], budgets))
            key = (r["seed"], bots)
            if key in seen:
                raise ValueError(f"Duplicate replay on line {n}. Use matches.jsonl.")
            seen.add(key)
            settings.add((r["goal"], tuple(sorted(bots)), ingest(db, n, r, bots)))
        if len(settings) != 1:
            raise ValueError("Expected one nonempty run with uniform settings and telemetry")


def summary(db):
    def rows(sql):
        return [dict(r) for r in db.execute(sql)]

    result = rows("""SELECT count(*) games,count(DISTINCT seed) seeds,goal,telemetry,
                     sum(winner=0) seat0_wins,round(avg(rounds),2) mean_rounds,
                     (SELECT count(*) FROM battles) battles FROM games""")[0]
    result["bots"] = rows("SELECT bot,budget,count(*) armies,sum(won) wins FROM players GROUP BY bot,budget")
    result["orders"] = rows("""SELECT round,action,count(*) placements FROM orders
                               GROUP BY round,action ORDER BY round,action""")
    result["fields"] = rows("""SELECT field,pos,count(*) rounds,sum(points) vp,sum(seat=-1) unclaimed
                               FROM awards JOIN fields USING(game,pos) GROUP BY field,pos ORDER BY field,pos""")
    # Like js/ui/13-stats-view.js, except one observation per army/card/phase.
    # Position baseline uses each eligible player-round once, not each card shown.
    result["cards"] = rows("""
    WITH buys AS (
        SELECT game,seat,phase,card,count(*) copies,won FROM purchases
        JOIN players USING(game,seat) GROUP BY game,seat,phase,card
    ), bought AS (
        SELECT phase,card,sum(copies) copies,count(*) taken,sum(won) wins
        FROM buys GROUP BY phase,card
    ), baseline AS (
        SELECT phase,position,avg(won) rate FROM (
            SELECT DISTINCT game,seat,phase,round,position,won FROM exposures WHERE legal=1
        ) GROUP BY phase,position
    ), rates AS (
        SELECT phase,card,count(*) eligible,sum(1-picked) passed,
               avg(CASE WHEN picked=0 THEN won END) pass_win,
               avg(CASE WHEN picked=1 THEN won-rate END) edge
        FROM card_outcomes JOIN baseline USING(phase,position) GROUP BY phase,card
    ), visible AS (
        SELECT phase,card,count(*) seen FROM (SELECT DISTINCT phase,card,game,seat FROM exposures)
        GROUP BY phase,card
    ), titles AS (
        SELECT phase,card FROM bought UNION SELECT phase,card FROM visible
    )
    SELECT phase,card,coalesce(copies,0) copies,coalesce(taken,0) taken,seen,
           CASE WHEN (SELECT telemetry FROM games LIMIT 1)='legal' THEN coalesce(eligible,0) END eligible,
           CASE WHEN (SELECT telemetry FROM games LIMIT 1)='legal' THEN coalesce(passed,0) END passed,
           round(100.0*coalesce(taken,0)/eligible,2) take_pct,round(100.0*wins/taken,2) taken_win_pct,
           round(100*pass_win,2) passed_win_pct,
           CASE WHEN taken>=20 AND passed>=20 THEN round(100*(1.0*wins/taken-pass_win),2) END impact_pp,
           CASE WHEN taken>=20 THEN round(100*edge,2) END adjusted_edge_pp,
           CASE WHEN taken>=50 THEN round(100*edge*taken/eligible,2) END pressure_pp
    FROM titles LEFT JOIN bought USING(phase,card) LEFT JOIN rates USING(phase,card)
    LEFT JOIN visible USING(phase,card)
    ORDER BY phase,taken DESC,card""")
    result["interpretation"] = (
        "Counts are match-seat-card per phase. Impact compares takers with legal non-takers "
        "(20 each). Adjusted edge compares first take to same score position (20 takes). "
        "Pressure weights edge by take rate (50 takes). Associations only. Missing legal "
        "telemetry or insufficient samples yield null."
    )
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("matches", type=Path)
    parser.add_argument("--db", type=Path, help="Create a new SQLite file. Default is in memory.")
    args = parser.parse_args()
    db = sqlite3.connect(":memory:")
    load(db, args.matches)
    report = summary(db)
    if args.db:
        with args.db.open("xb"):
            pass
        dest = sqlite3.connect(args.db)
        db.backup(dest)
        dest.close()
    print(json.dumps(report, ensure_ascii=True, indent=2))


if __name__ == "__main__":
    main()
