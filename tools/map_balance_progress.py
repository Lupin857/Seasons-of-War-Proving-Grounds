"""Refresh a provisional local report from complete games while a run is in progress."""
from pathlib import Path
import sqlite3,sys,os
from map_balance_insights import load, summary
from map_balance_patterns import patterns

def render(folder):
    with sqlite3.connect(':memory:') as db:
        load(db,folder/'matches.jsonl')
        s=summary(db)
        p=patterns(db)
        n=s['games']
        if s['telemetry']!='legal' or s['goal']!=10 or len(s['bots'])!=1 or s['bots'][0]['bot']!='hard':
            raise ValueError('Expected unrestricted Hard 10 VP self-play with legal offers')
        check=db.execute("pragma integrity_check").fetchone()[0]
        if check!='ok': raise ValueError(check)
        out=['# Oasis | Map balance study', '', f"**{n} independent matches · {s['battles']} battles · {s['mean_rounds']} rounds on average**", '',
             'Provisional while the run continues. Both seats play Hard with twice the standard number of sampled worlds, with no assigned strategy. The first player to reach 10 VP with a lead wins.',
             '', '## Opening decisions','',
             'Compare the two sides in the same match. If both took the same line, that match contributes no evidence to the comparison. The intervals are 95% Wilson intervals. Small samples and multiple comparisons make these leads for further tests.','',
             '| More of this than the opponent | Matches | Wins | Win rate | Interval |','|---|---:|---:|---:|---:|']
        for k,label in [('first_shop','Shop first'),('first_mobilize','Mobilize first'),('first_produce','Produce first'),('attack','R1 battles initiated'),('mobilize','R1 Mobilize orders'),('produce','R1 Produce orders'),('shop','R1 Shop orders'),('water_engine','Wind Farms or Harvesters bought through R2'),('gear','Gear through R2'),('tier1','Tier 1 units through R2'),('tier2','Tier 2 units through R2'),('tier3','Tier 3 units through R2'),('only1','Exclusively tier 1 through R2 (2+ purchases)'),('only3','Exclusively tier 3 through R2 (2+ purchases)'),('stock1','Water remaining after R1'),('fields1','Fields held after R1'),('vp1','VP after R1'),('vp2','VP after R2')]:
            r=p[k]
            if not r['n']:
                out.append(f'| {label} | 0 | — | — | — |')
                continue
            pct,lo,hi=r['rate_ci']
            out.append(f"| {label} | {r['n']} | {r['wins']} | {pct}% | {lo}–{hi}% |")
        out+=['','## Card Impact','','Impact is the win rate after taking a card minus the win rate after legally passing on it. Each player counts once per card per match per phase. The minimum is 20 takes and 20 passes. Players who can afford a card may already be ahead.','',
              '| Phase | Card | Taken | Passed | Win if taken | Win if passed | Impact (pp) |','|---|---|---:|---:|---:|---:|---:|']
        cards=sorted([c for c in s['cards'] if c['impact_pp'] is not None],key=lambda c:-c['impact_pp'])
        for c in cards:
            out.append("| {phase} | {card} | {taken} | {passed} | {taken_win_pct}% | {passed_win_pct}% | {impact_pp:+.1f} |".format(**c))
        if not cards: out.append('| No cards yet meet the sample minimum | | | | | | |')
        out+=['','## Checks and limitations','',f"The first seat won {s['seat0_wins']} of {n} matches. Each seed appears once. Seat and round initiative are distinct. The trailing player chooses initiative, and ties alternate.",
              '', 'Both Challengers now resolve to 2 Might from 1. The test suite also checks formation, hidden strength, gear assignment and legal supply. The AI still uses a heuristic formation, approximate hidden histories and scripted continuations. Win-rate gaps are associations.']
        tmp=folder/'progress.md.tmp'
        tmp.write_text('\n'.join(out)+'\n',encoding='utf8')
        os.replace(tmp,folder/'progress.md')
        return n
if __name__=='__main__':
    print(render(Path(sys.argv[1])))
