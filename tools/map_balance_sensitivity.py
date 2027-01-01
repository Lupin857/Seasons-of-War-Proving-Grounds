"""Balance sensitivity checks. Cluster both seats within the same seed."""
from collections import defaultdict
from math import sqrt
import json,sqlite3,sys
from pathlib import Path

def comparisons(db):
    db.row_factory=sqlite3.Row
    catalog={x['name']:x for x in json.loads((Path(__file__).resolve().parents[1]/'godot/map_catalog.json').read_text(encoding='utf8'))['cards']}
    players={(r['game'],r['seat']):r['won'] for r in db.execute('select * from players')}
    if db.execute('select count(*)=count(distinct seed) from games').fetchone()[0]!=1:
        raise ValueError('Use independent seeds')
    data=defaultdict(dict)
    for r in db.execute('''select * from (select *,row_number() over(partition by game,seat,phase,card order by choice,picked desc) rank from exposures where legal=1) where rank=1'''):
        # First legal decision, including later purchasers on the wait side.
        data[(r['phase'],r['card'])][r['game'],r['seat']]=(r['picked'],r['won'],r['position'],r['round'])
    def gap(vals,minimum=1):
        n=[0,0]; w=[0,0]
        for picked,won,*_ in vals:
            n[picked]+=1;w[picked]+=won
        return [n[1],n[0],round(100*(w[1]/n[1]-w[0]/n[0]),1) if min(n)>=minimum else None]
    out=[]
    for (phase,card),records in data.items():
        ever={(r['game'],r['seat']):(r['picked'],r['won']) for r in db.execute('select * from card_outcomes where phase=? and card=?',(phase,card))}
        a,b,impact=gap(ever.values(),20)
        if impact is None:continue
        rates=[sum(w for p,w in ever.values() if p==i)/n for i,n in enumerate((b,a))]
        influence=defaultdict(float)
        for (g,s),(p,w) in ever.items():influence[g]+=(w-rates[p])*(1/a if p else -1/b)
        err=196*sqrt(sum(x*x for x in influence.values()))
        strata=defaultdict(list)
        for v in records.values():strata[(v[2],min(3,v[3]))].append(v)
        weight=delta=0
        for vals in strata.values():
            x,y,d=gap(vals,2)
            if d is None:continue
            t=x*y/(x+y);weight+=t;delta+=d*t
        out.append([phase,card,a,b,impact,round(err,1),gap(records.values(),5),round(delta/weight,1) if weight else None,gap([v for (g,s),v in ever.items() if g>65],5)])
    early=defaultdict(lambda:defaultdict(int))
    for r in db.execute("select * from purchases where phase='shop' and round<=2"):
        c=catalog[r['card']]; x=early[r['game'],r['seat']]
        x[c['kind']]+=1
        if c['kind']=='unit': x['tier'+str(c['cost'])]+=1
        if c['name'] in ('Moisture Harvester','Wind Farm'):x['income']+=1
        if r['round']==2 and c['kind']=='gear':x['gear2']+=1
    for r in db.execute('select * from scoring where round=1'):
        x=early[r['game'],r['seat']];x['vp']=r['vp'];x['water']=r['water']
    for r in db.execute('select * from battles where round=1'):early[r['game'],r['attacker']]['attacks']+=1
    patterns={}
    for k in ['gear','income','attacks','tier1','tier2','tier3','support','unit','water','gear2']:
        vals=defaultdict(lambda:[0,0])
        for (g,s),win in players.items():
            mine,other=early[g,s],early[g,1-s]
            if mine[k]<=other[k]:continue
            for group in ('all','early' if g<=40 else 'later','ahead' if mine['vp']>other['vp'] else 'behind' if mine['vp']<other['vp'] else 'tied'):
                vals[group][0]+=win;vals[group][1]+=1
        patterns[k]=vals
    return {'patterns':patterns,'cards':sorted(out,key=lambda row:-row[4])}
if __name__=='__main__':
    with sqlite3.connect(Path(sys.argv[1]).resolve(strict=True).as_uri()+'?mode=ro',uri=True) as db:
        print(json.dumps(comparisons(db)))
