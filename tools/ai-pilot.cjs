// Build an isolated pilot from the same shared Map runner and rule files.
// Usage: node tools/ai-pilot.cjs <frozen-folder-name> <run-name>
const fs=require('node:fs'),path=require('node:path'),crypto=require('node:crypto');
const [control,run]=process.argv.slice(2);
if(![control,run].every(s=>s && /^[a-z0-9-]+$/.test(s)) || control===run)throw Error('Use distinct local study names');
const root=path.join(__dirname,'..'), local=path.join(root,'.playtest'),dir=path.join(local,run);
const hashes={},sha=b=>crypto.createHash('sha256').update(b).digest('hex').toUpperCase();
const read=f=>fs.readFileSync(path.join(root,f));
function put(f,data){
  let dest=path.join(dir,f);fs.mkdirSync(path.dirname(dest),{recursive:true});fs.writeFileSync(dest,data,{flag:'wx'});hashes[f]=sha(data);
}
fs.mkdirSync(dir);
for(const folder of ['godot','godot/map']){
  for(const f of fs.readdirSync(path.join(root,folder)))if(f!=='.godot'&&/\.(gd|json|godot)$/.test(f)){
   const bytes=read(folder+'/'+f);
   put(folder+'/'+f, f==='project.godot'?bytes.toString().replace(/^(theme\/custom|config\/icon|run\/main_scene[^=]*)=.*$/gm,''):bytes);
  }
}
put('tools/test-map.ps1',read('tools/test-map.ps1'));
const old=path.join(local,control), manifest=JSON.parse(fs.readFileSync(path.join(old,'manifest.json'),'utf8').replace(/^\uFEFF/,''));
const names=['map_ai','ai_search','ai_world','ai_policy','ai_marches','ai_formation'];
for(const n of names){
 const f=n+'.gd',source=fs.readFileSync(path.join(old,f));
 if(!manifest.some(x=>x.File===f&&x.Hash===sha(source)))throw Error('Changed control '+f);
 let text=source.toString();
 for(const key of names)text=text.replaceAll('res://'+(key==='map_ai'?'':'map/')+key+'.gd','res://frozen/'+key+'.gd');
 put('godot/frozen/'+f,text);
}
let runner=read('godot/tests/map_balance_run.gd').toString().replaceAll('\r\n','\n');
function patch(a,b){if(!runner.includes(a))throw Error(a);runner=runner.replace(a,b)}
patch('extends SceneTree','extends SceneTree\nconst Frozen = preload("res://frozen/map_ai.gd")');
patch('var bots := [AI.new(seats[0]), AI.new(seats[1])]','var bots := [AI.new("hard"),Frozen.new("hard")]\n\tif swap: bots.reverse()\n\tvar started := Time.get_ticks_msec()\n\tvar costs := [0,0]\n\tvar counts := [0,0]');
patch('bot: AI,','bot,');patch('var action := bot.resolve_action','var action: Array = bot.resolve_action');
patch('"seats":seats','"seats":["previous","adaptive"] if swap else ["adaptive","previous"],"decision_ms":costs,"counts":counts');
patch('var formations := [bots[0].formation(rules,0),bots[1].formation(rules,1)]','var formations := []\n\t\t\t\tfor actor in 2:\n\t\t\t\t\tvar clock := Time.get_ticks_msec()\n\t\t\t\t\tformations.append(bots[actor].formation(rules,actor))\n\t\t\t\t\tcosts[actor] += Time.get_ticks_msec()-clock\n\t\t\t\t\tcounts[actor] += 1');
patch('row.scoring.append({','print("PILOT_ROUND ",seed_value," swap ",swap," round ",state.round_number," score ",state.scores," elapsed ms ",Time.get_ticks_msec()-started)\n\t\t\t\trow.scoring.append({');
patch('var starter: int =','var clock := Time.get_ticks_msec()\n\t\t\t\tvar starter: int =');
patch('if not rules.next_round','if chooser >= 0:\n\t\t\t\t\tcosts[chooser] += Time.get_ticks_msec()-clock\n\t\t\t\t\tcounts[chooser] += 1\n\t\t\t\tif not rules.next_round');
patch('row.error = _decision(rules, bots[state.active], row)','var actor := state.active\n\t\t\t\tvar clock := Time.get_ticks_msec()\n\t\t\t\trow.error = _decision(rules, bots[actor], row)\n\t\t\t\tcosts[actor] += Time.get_ticks_msec()-clock\n\t\t\t\tcounts[actor] += 1');
patch('\trow.rounds =','\t\tfor bot in bots:\n\t\t\tif bot.last_report.any(func(item): return item.get("invalid",0)>0):\n\t\t\t\trow.error = "Invalid search trial"\n\t\t\t\treturn row\n\trow.rounds =');
patch('print("OASIS_BALANCE ", JSON.stringify(row))','row.erase("actions")\n\t\t\trow.erase("choices")\n\t\t\tprint("OASIS_BALANCE ", JSON.stringify(row))');
patch('for pair_index in int(options.pairs):','if options.pairs != 1 or options.games != 2 or options.goal != 10 or options.budget != 1 or options["other-budget"] != 1:\n\t\tquit(2)\n\t\treturn\n\tfor pair_index in int(options.pairs):');
for(const seed of [910031,910032,910033])put('godot/tests/pilot_'+seed+'.gd',runner.replace('"seed":1,','"seed":'+seed+','));
put('godot/tests/pilot_smoke.gd',runner.replace('func _initialize() -> void:', 'func _initialize() -> void:\n\tvar a := AI.new("hard")\n\tvar b := Frozen.new("hard")\n\tvar r := Rules.new(10,47,false)\n\tr.state.phase = "move"\n\tr.state.order = {"action":"Mobilize","at":0,"seat":0}\n\tr.state.scores = [9,0]\n\tfor bot in [a,b]:\n\t\tvar game := Rules.new(10,1,false,AI.Search.World.fork(r.state))\n\t\tif bot.resolve_action(game).is_empty() or game.state.winner != 0:\n\t\t\tquit(1)\n\t\t\treturn\n\tprint("PASS isolated Hard pair smoke")\n\tquit()\n\nfunc unused() -> void:'));
put('manifest.json',JSON.stringify({control,manifest,hashes},null,1));
console.log(dir);

