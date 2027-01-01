"""Post-hoc unrestricted Map self-play diagnostics. Each comparison uses one row per match."""
import json, math, sqlite3, sys
from pathlib import Path

def interval(w,n):
    if n == 0: return None
    z=1.96
    p=w/n
    center=(p+z*z/(2*n))/(1+z*z/n)
    half=z*math.sqrt(p*(1-p)/n+z*z/(4*n*n))/(1+z*z/n)
    return [round(100*x,1) for x in [p,center-half,center+half]]

def patterns(db):
    db.row_factory=sqlite3.Row
    games={g["game"]:g["winner"] for g in db.execute("SELECT * FROM games")}
    if len(games)!=db.execute("SELECT count(DISTINCT seed) FROM games").fetchone()[0]:
        raise ValueError("Only independent seeds are supported")
    # A player can match several patterns. Compare only discordant games.
    sides={(g,s):dict.fromkeys(["produce","mobilize","attack","water_engine","gear","tier1","tier2","tier3","units","spend","vp1","vp2","stock1","fields1","home_shop","first_mobilize","first_shop"],0) for g in games for s in (0,1)}
    cards={c["name"]:c for c in json.loads((Path(__file__).resolve().parents[1]/"godot/map_catalog.json").read_text(encoding="utf8"))["cards"]}
    for a in sides.values():
        a.update(shop=0,first_produce=0)
    for x in db.execute("SELECT * FROM orders WHERE round=1 ORDER BY game,seq"):
        a=sides[x["game"],x["seat"]]
        k=x["action"].lower()
        if not a.get("started"):
            a["first_"+k]=1
            a["started"]=1
        if k=="shop" and x["pos"]>=3: a["home_shop"]+=1
        a[k]=a.get(k,0)+1
    for x in db.execute("SELECT * FROM purchases WHERE round<=2 AND phase='shop'"):
        a=sides[x["game"],x["seat"]]
        c=cards[x["card"]]
        a["spend"]+=x["price"]
        if c["kind"]=="unit":
            a["units"]+=1
            a["tier"+str(c["cost"])]+=1
        if c["kind"]=="gear": a["gear"]+=1
        if c["name"] in ("Wind Farm","Moisture Harvester"): a["water_engine"]+=1
    for a in sides.values():
        for t in (1,3): a["only"+str(t)]=int(a["units"]>=2 and a["tier"+str(t)]==a["units"])
    for x in db.execute("SELECT * FROM battles WHERE round=1"):
        sides[x["game"],x["attacker"]]["attack"]+=1
    for x in db.execute("SELECT * FROM scoring WHERE round<=2"):
        a=sides[x["game"],x["seat"]]
        a["vp"+str(x["round"])]=x["vp"]
        if x["round"]==1: a["stock1"]=x["water"]
    for x in db.execute("SELECT * FROM awards WHERE round=1 AND seat>=0"):
        sides[x["game"],x["seat"]]["fields1"]+=1
    def compare(k):
        larger=[(g,int(sides[g,1][k]>sides[g,0][k])) for g in games if sides[g,1][k]!=sides[g,0][k]]
        wins=sum(games[g]==s for g,s in larger)
        return dict(nonzero=sum(a[k]>0 for a in sides.values()),n=len(larger),wins=wins,rate_ci=interval(wins,len(larger)),
                    by_seat=[[sum(games[g]==s for g,s in larger if s==i),sum(s==i for g,s in larger)] for i in (0,1)])
    out={k:compare(k) for k in next(iter(sides.values())) if k!="started"}
    out["seat0"]=interval(sum(s==0 for s in games.values()),len(games))
    out["order_mix"]=[list(x) for x in db.execute("""SELECT plan,count(*) FROM (SELECT game,seat,group_concat(action,'/') plan FROM (SELECT * FROM orders WHERE round=1 ORDER BY game,seat,seq) GROUP BY game,seat) GROUP BY plan ORDER BY count(*) DESC LIMIT 10""")]
    out["battle_outcomes"]=[list(x) for x in db.execute("SELECT round,count(*),sum(winner=attacker),sum(winner<0) FROM battles GROUP BY round")]
    return out

if __name__=="__main__":
    path=Path(sys.argv[1]).resolve(strict=True)
    with sqlite3.connect(path.as_uri()+"?mode=ro",uri=True) as db:
        print(json.dumps(patterns(db),indent=2))
