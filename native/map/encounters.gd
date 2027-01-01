extends "shop.gd"
const Gear = preload("res://map/equipment.gd")
const Policy = preload("res://map/ai_policy.gd")
var result := {}
var clashes := 0
var finished := 0

func items(out, names):
	out.append(names.size())
	for name in names: out.append(titles.find(name))

func snapshot(s) -> Array:
	var out = super.snapshot(s)
	out.append_array([s.order.get("pack_origin",-1),s.order.get("pack_home",-1),s.order.get("pack_limit",5)])
	for seat in 2:
		var p = s.players[seat]
		for u in p.units: items(out,Gear.items(u))
		out.append(p.recover.size())
		for u in p.recover:
			out.append_array([u.id,u.at,titles.find(u.name)])
			items(out,Gear.items(u))
		out.append(s.sightings[seat].size())
		for group in s.sightings[seat]:
			out.append_array([int(group.get("token",false)),group.places.size()])
			out.append_array(group.places)
			out.append(group.faces.size())
			for face in group.faces:
				out.append(titles.find(face.name))
				items(out,face.items)
	if not s.battle.is_empty():
		var b = s.battle
		out.append_array([b.at,b.attacker,b.attack_size])
		for seat in 2:
			out.append_array([b.bonuses[seat].arm,b.bonuses[seat].sh,b.armies[seat].size()])
			for u in b.armies[seat]:
				out.append_array([u.id,u.at,titles.find(u.name)])
				items(out,Gear.items(u))
	if s.phase=="battle":
		out.append(result.winner)
		for seat in 2:
			out.append_array([result.water[seat],result.map_survivors[seat].size()])
			for u in result.map_survivors[seat]:
				out.append(u.map_id)
				items(out,Gear.items(u))
	return out

const Search = preload("res://map/ai_search.gd")
const World = preload("res://map/ai_world.gd")
const KINDS = ["starter","draft","plan","reveal","shift","deploy","draw","buy","pass","skip","sell","sell_support","move"]

func menus(g):
	var s = g.state
	if s.phase=="formation":
		for seat in 2:
			var deck_menu = Search.Formation.choices(g,seat,Policy.new())
			var values = [seat,deck_menu.size()]
			for action in deck_menu:
				values.append(action[1].size())
				for u in action[1]:
					values.append_array([u.map_id,titles.find(u.name),u.arm,u.sh])
					items(values,Gear.items(u))
			output.store_line("L "+" ".join(values))
	if s.phase in ["formation","score","produce_move"] and s.winner<0:
		for seat in 2:
			if s.phase=="score" and seat!=g.first_chooser(): continue
			if s.phase=="produce_move" and seat!=s.active: continue
			var key=10000+s.round_number*11+seat+clashes
			var world=World.sample(s,key,seat)
			var values=snapshot(world)
			output.store_line("W "+" ".join([seat,key,world.rng.state,values.size()]+values))
	if s.phase=="formation": return
	for early in [false,true]:
		var actions = Search.choices(g,early)
		var data = [int(early),actions.size()]
		for a in actions:
			var v = [KINDS.find(a[0])]
			match a[0]:
				"plan": v.append_array([Rules.ACTIONS.find(a[1]),a[2]])
				"sell_support": v.append_array([a[1],titles.find(a[2])])
				"move":
					v.append(a[1].size())
					v.append_array(a[1])
					if a.size()>2: v.append_array(a[2])
				_: v.append_array(a.slice(1))
			data.append(v.size())
			data.append_array(v)
		output.store_line("M "+" ".join(data))

func emit_step(g,cmds,cmd,valid:=true):
	if valid: menus(g)
	super.emit_step(g,cmds,cmd,valid)

func fight(g):
	menus(g)
	var input = []
	var data = []
	for seat in 2:
		var formation = Policy.new().formation(g,seat)
		input.append(formation)
		data.append(formation.size())
		for u in formation:
			data.append_array([u.map_id,titles.find(u.name),u.arm,u.sh])
			items(data,Gear.items(u))
	result = g.enter_battle(input,false).battle
	var state = snapshot(g.state)
	output.store_line("B "+" ".join(data+[state.size()]+state))
	g.finish_battle(result)
	state=snapshot(g.state)
	output.store_line("F "+" ".join([state.size()]+state))
	clashes+=1

func _initialize():
	output=FileAccess.open(ProjectSettings.globalize_path("res://")+"../.playtest/native-map/encounters.txt",FileAccess.WRITE)
	for key in range(1,25):
		var g=Rules.new(10,key,true)
		var s=g.state
		var cmds=[]
		if titles.is_empty():
			titles=s.cards.keys()
			output.store_line("T "+"|".join(titles))
		deal(g,key)
		for j in 4:
			emit_step(g,cmds,[0,s.active,key%s.draft.size(),0])
			if s.phase=="shop": visit(g,cmds,key+j)
		for r in 24:
			assert(s.phase=="planning")
			for j in 8:
				var loc=3+s.active
				if j<4:
					emit_step(g,cmds,[1,s.active,1,2*((key+r+j/2)%2)])
				else: emit_step(g,cmds,[1,s.active,0 if j<6 else 2,loc])
			for step in 80:
				match s.phase:
					"score": break
					"resolve": emit_step(g,cmds,[2,g.exposed(s.active)[0],0,0])
					"shop": visit(g,cmds,key+step+3*r)
					"produce_move": emit_step(g,cmds,[4,0,0,0])
					"move":
						var army=g.origins(s.active,s.order.at)
						if army.is_empty() or g.at(s.active,s.order.at).size()>=5:
							emit_step(g,cmds,[4,0,0,0])
						else: emit_step(g,cmds,[3,army[0].id,0,0])
					"formation": fight(g)
					_: assert(false)
			assert(s.phase=="score")
			menus(g)
			if s.winner>=0:
				finished+=1
				break
			var chooser=g.first_chooser()
			var home=g.recovering(0)
			var keep=home.slice(0,5).map(func(u): return u.id) if home.size()>5 else []
			var starter=-1 if chooser<0 else (key+r)%2
			var ok=g.next_round(keep,chooser,starter)
			assert(ok)
			var state=snapshot(s)
			output.store_line("N "+" ".join([chooser,starter,keep.size()]+keep+[state.size()]+state))
		output.store_line("E")
	output.close()
	print("PASS encounters ",clashes," finished ",finished)
	quit()
