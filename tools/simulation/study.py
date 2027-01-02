"""Manual, deterministic native studies. Only synthetic offline games are recorded."""
import concurrent.futures, csv, gzip, hashlib, json, math, os, statistics, subprocess, sys, time
from collections import defaultdict
from pathlib import Path
from build import build

env=os.environ
study=env['STUDY']
n=int(env['GAMES'])
sha=env['GITHUB_SHA']
first=int(env['FIRST']) or 1+int(hashlib.sha256(env['GITHUB_RUN_ID'].encode()).hexdigest(),16)%1900000000
challenger=env.get('CHALLENGER','')
rule=env.get('RULE','')
title=env.get('CARD','') if rule=='price' else ''
value=int(env['VALUE']) if study=='rules' else None
if study not in ('ai','rules','balance') or n not in (16,128,512,1000,2000) or not 1<=first<=2000000000:
    raise ValueError('Invalid study, game count or seed')
if study=='ai' and challenger not in ('tree','hard2','hard4'): raise ValueError('Choose a challenger')
if study=='rules' and rule not in ('price','opening_water','target'): raise ValueError('Choose a rule')
deals=n//2 if study=='ai' else n
arms=1 if study=='balance' else 2
plan=dict(study=study,games=n,first=first,revision=sha,challenger=challenger,rule=rule,card=title,value=value)

def simulate(index):
    start=time.monotonic()
    build('base')
    if study=='rules':build('variant',rule,value,title)
    def play(i):
        for arm in range(arms):
            seats=['hard','hard']
            if study=='ai':seats[arm]=challenger
            binary='variant/match' if study=='rules' and arm else 'base/match'
            raw=subprocess.check_output([binary,str(first+i),*seats],timeout=600)
            g=json.loads(raw)
            if g['seed']!=first+i or g['error'] or g['winner'] not in (0,1) or g['scores'][g['winner']]<g['goal']:
                raise RuntimeError('invalid match')
            g.update(arm=arm,seats=seats,budgets=[{'hard2':2,'hard4':4}.get(s,1) for s in seats],
                     swap=bool(study=='ai' and arm),engine=g['policy'],policy='/'.join(seats))
            yield g
    Path('parts').mkdir(exist_ok=True)
    with gzip.open(f'parts/{index}.jsonl.gz','wt',compresslevel=3) as out:
        with concurrent.futures.ThreadPoolExecutor(4) as pool:
            for rows in pool.map(lambda i:list(play(i)),range(index,deals,8)):
                for g in rows:print(json.dumps(g,separators=(',',':')),file=out)
        print(json.dumps(dict(plan=plan,seconds=time.monotonic()-start)),file=out)

def observations(g):
    # Count each seat at most once per card per game.
    offered={(x['seat'],name) for x in g['choices'] if x['phase']=='shop'
             for name,legal in zip(x['offers'],x['legal']) if legal}
    bought={(x['seat'],x['card']) for x in g['purchases']}
    if not bought<=offered:raise ValueError('purchase without recorded opportunity')
    return offered,bought

def overview(g):
    deficits=[max(x['scores'])-x['scores'][g['winner']] for x in g['scoring'][:-1]]
    return [g['margin'],g['rounds'],int(g['winner']==0),int(g['margin']<=2),
            int(max(deficits,default=0)>=3),len(g['purchases']),g['seconds']]

def report():
    dest=Path('results')
    dest.mkdir(exist_ok=True)
    stats=[{},{}]; cards=defaultdict(lambda:[0]*4);duration=[];engines=set()
    costs=[[],[]]; summaries=[]
    for index in range(8):
        with gzip.open(f'parts/{index}.jsonl.gz','rt') as f:
            for line in f:
                g=json.loads(line)
                if 'plan' in g:
                    if g['plan']!=plan:raise ValueError('mismatched shards')
                    duration.append(g['seconds']); continue
                arm=g['arm'];seed=g['seed'];engines.add(g['engine'])
                if seed in stats[arm]: raise ValueError('duplicate game')
                stats[arm][seed]=(g['winner'],overview(g))
                summaries.append([seed,arm,g['winner'],*g['scores'],g['rounds'],g['seconds']])
                for seat,c in enumerate(g['costs']):
                    role=int(seat==arm) if study=='ai' else arm
                    costs[role].extend(c['us'])
                offered,bought=observations(g)
                for seat,name in offered:
                    role=int(seat==arm) if study=='ai' else arm
                    row=cards[role,name];k=0 if (seat,name) in bought else 2
                    row[k]+=1;row[k+1]+=int(g['winner']==seat)
    seeds=range(first,first+deals)
    if len(engines)!=1 or len(duration)!=8 or any(set(stats[a])!=set(seeds) for a in range(arms)):
        raise ValueError('incomplete study')
    def write(name,header,rows):
        with (dest/name).open('w',newline='') as f:
            w=csv.writer(f);w.writerow(header);w.writerows(rows)
    write('games.csv',['seed','arm','winner','vp0','vp1','rounds','seconds'],sorted(summaries))
    names=['Hard',challenger if study=='ai' else 'Variant']
    msg=[f'# Oasis {study} • {arms*deals} games',f'Engine {next(iter(engines))} · {sha[:12]} · first seed {first} · {deals} independent deals',
         f'Longest of 8 parallel shards {max(duration)/60:.1f} min including compilation · up to 4 simultaneous games each']
    if study=='rules':msg.append(f'Variant {rule} {title} = {value}. Same starting seeds in both arms.')
    if study=='ai':
        scores=[(int(stats[0][s][0]==0)+int(stats[1][s][0]==1))/2 for s in seeds]
        w,l=scores.count(1),scores.count(0)
        p=min(1,2*sum(math.comb(w+l,i) for i in range(min(w,l)+1))/2**(w+l))
        avg=statistics.mean(scores);h=2.576*statistics.stdev(scores)/math.sqrt(deals)
        msg+=[f'**{challenger} vs Hard** · {avg:.2%} wins · approximate paired 99% interval {max(0,avg-h):.2%} to {min(1,avg+h):.2%}',
              f'Sweeps / splits / losses {w} / {deals-w-l} / {l} · two-sided paired sign p = {p:.4g}. Small samples are diagnostics only.']
    else:
        msg+=['| Metric | Hard |'+(' Variant | Paired change (approx. 95% interval) |' if arms==2 else ''),
              '|---|---:|'+('---:|---:|' if arms==2 else '')]
        for i,label in enumerate(['Winning margin','Rounds','Seat 0 wins (%)','Margin ≤2 (%)','Winner previously trailed by ≥3 VP (%)','Purchases per game','Seconds per game']):
            groups=[[stats[a][s][1][i]*(100 if '%' in label else 1) for s in seeds] for a in range(arms)]
            row='| '+label+' |'+' |'.join(f'{statistics.mean(xs):.2f}' for xs in groups)+' |'
            if arms==2:
                delta=[b-a for a,b in zip(*groups)]
                m=statistics.mean(delta); h=1.96*statistics.stdev(delta)/math.sqrt(deals)
                row+=f' {m:+.2f} ({m-h:+.2f} to {m+h:+.2f}) |'
            msg.append(row)
    msg.append('')
    for j,t in enumerate(costs[:arms]):
        msg.append(f'{names[j]} mean decision {statistics.mean(t)/1000:.2f} ms · p95 {sorted(t)[math.ceil(.95*len(t))-1]/1000:.2f} ms')
    rows=[]
    for (role,name),(b,bw,k,kw) in sorted(cards.items()):
        impact=round(100*(bw/b-kw/k),2) if b and k else None
        rows.append([names[role],name,b+k,b,round(100*b/(b+k),2),bw,k,kw,impact])
    write('cards.csv',['policy','card','eligible_seat_games','buyers','take_pct','buyer_wins','skippers','skipper_wins','raw_impact_pp'],rows)
    msg+=['','### Most frequently bought cards','| Policy | Card | Buyers / eligible | Take | Raw impact (pp) |','|---|---|---:|---:|---:|']
    for role in names[:arms]:
        for r in sorted([r for r in rows if r[0]==role],key=lambda r:-r[3])[:8]:
            msg.append(f'| {role} | {r[1]} | {r[3]} / {r[2]} | {r[4]}% | {r[8] if r[8]!=None else "—"} |')
    msg+=['','Raw impact compares buyer and nonbuyer win rates among seats with a legal opportunity, once per game. This association can reflect an existing lead. Check the counts in cards.csv before interpreting it. Comebacks use end-of-round scores.']
    text='\n'.join(msg)+'\n'
    (dest/'summary.md').write_text(text)
    (dest/'plan.json').write_text(json.dumps(plan,indent=2))
    with open(env.get('GITHUB_STEP_SUMMARY','summary.md'),'a') as f:f.write(text)
    print(text)
if __name__=='__main__':
    if sys.argv[1]=='simulate':simulate(int(sys.argv[2]))
    elif sys.argv[1]=='report':report()
    else:raise ValueError('unknown task')
