"""Compile the checked-out native balance recorder in a private staging directory."""
from pathlib import Path
import json, shutil, subprocess, sys

def once(text, old, new):
    if text.count(old)!=1:
        raise RuntimeError('Native API changed. Review simulation adapter: '+old)
    return text.replace(old,new)

def build(dest, rule='baseline', value=10, title=''):
    dst=Path(dest).resolve()
    dst.mkdir(parents=True,exist_ok=False)
    for folder in ('godot','tools/native-strength'):
        (dst/folder).mkdir(parents=True,exist_ok=True)
    shutil.copytree('native',dst/'native',ignore=shutil.ignore_patterns('*.exe','*.dll','*.pdb'))
    for tool in ('native-combat.cjs','native-map-catalog.cjs'):
        shutil.copy('tools/'+tool,dst/'tools')
    data=json.loads(Path('godot/map_catalog.json').read_text())
    cards={c['name']:c for c in data['cards']}
    target=10
    if rule=='price':
        c=cards[title]
        if c['kind'] not in ('unit','support','gear') or not 1<=value<=9 or value==c['cost']:
            raise ValueError('Use an exact non-token title and a different price from 1 to 9')
        # Unit cost also indexes the deck. Change only the shop quote.
        shop=dst/'native/map/shop.hpp'
        quote=f'(name == {json.dumps(title)} ? {value} : cards.at(name).cost) - discount'
        shop.write_text(once(shop.read_text(),'cards.at(name).cost - discount',quote))
    elif rule=='target' and 5<=value<=20 and value!=10:
        target=value
    elif rule=='opening_water' and 0<=value<=12 and value!=2:
        game=dst/'native/map/game.hpp'
        game.write_text(once(game.read_text(),'water{2, 2}',f'water{{{value}, {value}}}'))
    elif rule!='baseline':
        raise ValueError('Invalid or unchanged rule')
    (dst/'godot/map_catalog.json').write_text(json.dumps(data))
    # Mirror godot/map/catalog.gd and the compact native combat fixture.
    values={}
    for line in Path('godot/map/catalog.gd').read_text().splitlines():
        if 'for name in [' in line and 'state.combat[name].v = [' in line:
            names,number=line.strip().split(': state.combat[name].v = ')
            for name in json.loads(names.removeprefix('for name in ')):
                values[name]=json.loads(number)[0]
    if not values: raise RuntimeError('Combat catalog changed')
    legacy=json.loads(Path('godot/catalog.json').read_text())
    combat={}
    for name,c in cards.items():
        if c['kind'] not in ('gear','unit'): continue
        gear=c['kind']=='gear'
        spec=legacy['buildings' if gear else 'units'].get(name,{})
        combat[name]=dict(power=(spec.get('p') or [0])[0] if gear else c['power'],
            value=values.get(name,1),bonus=c['power'] if gear else (spec.get('lv') or [0])[0],gear=gear)
    (dst/'map.catalog.json').write_text(json.dumps(combat))
    def run(*args): subprocess.run(args,cwd=dst,check=True)
    run('node','tools/native-combat.cjs','prepare','map')
    run('node','tools/native-map-catalog.cjs','map_catalog.hpp')
    src=Path('tools/native-strength/balance.cpp').read_text()
    src=once(src,'if (argc != 2) return 2;', 'if (argc != 4) return 2;')
    src=once(src,'map::Session session(seed,10);','''map::Session session(seed,TARGET);
    for(int i=0;i<2;++i){
        string mode=argv[2+i];
        require(mode=="tree" || mode=="hard" || mode=="hard2" || mode=="hard4","policy");
        require(session.configure(i,"hard",false,mode=="tree",
            mode=="hard4"?4:mode=="hard2"?2:1),"configuration");
    }'''.replace('TARGET',str(target)))
    (dst/'tools/native-strength/balance.cpp').write_text(src)
    run('g++','-std=c++17','-DNDEBUG','-O3','-I.','tools/native-strength/balance.cpp','-o','match')

if __name__=='__main__':build(sys.argv[1])
