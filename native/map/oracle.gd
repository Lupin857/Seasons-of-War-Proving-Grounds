extends SceneTree
# Deterministic transcript for offline differential tests only.
const Rules = preload("res://map_rules.gd")
const PHASES = ["draft","planning","resolve","shop","move","score","produce_move","formation","battle"]
const EVENTS = ["PRODUCE","CARD_BOUGHT","UNIT_BOUGHT","UNIT_SOLD"]
const TYPES = ["GAIN_WATER","GAIN_MIGHT","GAIN_SHIELD","WORKSHOP_BUY","GRANT_MOVE"]
const EXCLUDED = ["Pipewalker","Dew Collector","Recruiter","Scrap Dealer"]
var titles := []
var output: FileAccess

func order(o: Dictionary) -> Array:
	return [o.get("seat",-1),Rules.ACTIONS.find(o.get("action","")),o.get("at",-1)]

func snapshot(s) -> Array:
	var out := [PHASES.find(s.phase),s.round_number,s.active,s.first,s.winner]
	out.append_array(order(s.order))
	for seat in 2:
		var p: Dictionary = s.players[seat]
		out.append_array([s.scores[seat],p.water,p.units.size()])
		for u in p.units: out.append_array([u.id,u.at,titles.find(u.name)])
		for pool in [p.orders,s.unrevealed_orders[seat]]:
			for a in Rules.ACTIONS: out.append(pool.get(a,0))
	for stack in s.board.stacks:
		out.append(stack.size())
		for o in stack: out.append_array(order(o))
	out.append(s.draft.size())
	for name in s.draft + s.market.row + s.market.stock: out.append(titles.find(name))
	out.append_array([s.market.draws,s.market.unit_buys,s.market.market_buys,int(s.market.fallback)])
	for pile in s.market.unit_decks + [s.market.hand]:
		out.append(pile.size())
		for name in pile: out.append(titles.find(name))
	var m = s.market
	out.append_array([s.board.next_id,m.row.size(),m.fence_count,int(m.workshop),s.workshop_buys,s.produce_moves,
		s.pack_route.get("from",-1),s.pack_route.get("to",-1),titles.find(m.offer_source)])
	out.append(-1 if s.deployment.is_empty() else s.deployment.unit.id)
	var opts: Array = s.deployment.get("options",[])
	out.append(opts.size())
	out.append_array(opts)
	for pile in [m.fence_offers,m.pending_offers]:
		out.append(pile.size())
		for name in pile: out.append(titles.find(name))
	for seat in 2:
		var player = s.players[seat]
		out.append_array([player.arm,player.sh])
		for pile in [player.support,player.gear,player.discard,s.seen_gear[seat]]:
			out.append(pile.size())
			for name in pile: out.append(titles.find(name))
	out.append(s.effect_log.size())
	for e in s.effect_log:
		out.append_array([EVENTS.find(e.trigger),e.seat,titles.find(e.source),TYPES.find(e.type),int(e.amount)])
	return out

func apply_cmd(g, c: Array) -> bool:
	match c[0]:
		0: return g.pick_draft(c[1],c[2])
		1: return g.place_order(c[1],Rules.ACTIONS[c[2]],c[3])
		2: return g.reveal(c[1])
		3: return g.move([c[1]])
		4:
			g.finish_order()
			return true
		5: return g.next_round([],c[1],c[2])
		6: return g.draw_units(g.state.active,c[1])
		7: return g.buy(c[1],c[2])
		8: return g.skip_fence()
		9: return g.deploy_pipewalker(c[1])
		10: return g.sell(c[1],c[2])
		11: return g.sell_support(c[1],titles[c[2]])
		12: return g.reorder_support(g.state.active,c[1],c[2])
		13: return g.produce_shift(c[1],c[2])
	return false

func emit_step(g, cmds, cmd, valid := true) -> void:
	var before := snapshot(g.state)
	if not valid and cmd[0]==7 and g.can_start_purchase(g.state.active,cmd[1]):
		var saved = g.state.effect_log
		g.state.effect_log=[]
		before=snapshot(g.state)
		g.state.effect_log=saved
	var ok := apply_cmd(g,cmd)
	var after := snapshot(g.state)
	# An affordable but invalid replacement clears the transient effect log
	# in Shop.buy(). Match it explicitly without allowing any other mutation.
	assert(ok == valid and (valid or before == after))
	output.store_line("S " + " ".join(cmd + [int(ok),after.size()] + after))
	cmds.append(cmd)

func deal(g,key: int) -> void:
	var s = g.state
	var initial: Array = [key,s.rng.state]
	var field_list = JSON.parse_string(FileAccess.get_file_as_string("res://map_catalog.json")).fields
	for f in s.board.fields: initial.append_array([field_list.find_custom(func(x):return x.name==f.name),int(f.vp),int(f.name=="Hidden Reservoir"),int(f.name=="Pipe Spigot"),int(f.name=="Namak River")])
	initial.append(s.market.row.size()+s.market.stock.size())
	for name in s.draft + s.market.row + s.market.stock: initial.append(titles.find(name))
	for deck in s.market.unit_decks:
		initial.append(deck.size())
		for name in deck: initial.append(titles.find(name))
	output.store_line("G " + " ".join(initial))

func record_game(g, n: int, key: int) -> Array:
	var cmds := []
	var s = g.state
	deal(g,key)
	emit_step(g,cmds,[0,1,0,0],false)
	while s.phase=="draft": emit_step(g,cmds,[0,s.active,n%s.draft.size(),0])
	while s.winner<0 and s.round_number<15:
		emit_step(g,cmds,[1,1-s.active,1,0],false)
		var leader := n%2
		for i in 8:
			var loc: int = s.active*2
			if s.active==leader and s.round_number>1: loc=1
			if (i/2+n)%2==0 and i>=4:
				var shop_at: int = (n+s.round_number)%3
				if not g.can_place_order(s.active,"Shop",shop_at): shop_at=3+s.active
				emit_step(g,cmds,[1,s.active,0,shop_at])
			elif (i/2+n)%2==0: emit_step(g,cmds,[1,s.active,2,(n+i+s.round_number)%3])
			else: emit_step(g,cmds,[1,s.active,1,loc])
		while s.phase=="resolve":
			var spots: Array = g.exposed(s.active)
			emit_step(g,cmds,[2,spots[n%spots.size()],0,0])
			if s.phase=="shop":
				emit_step(g,cmds,[6,0,0,0],false)
				for j in 2: emit_step(g,cmds,[6,1+(n+s.round_number+j)%3,0,0])
				emit_step(g,cmds,[6,1,0,0],false)
				emit_step(g,cmds,[4,0,0,0])
			elif s.phase=="move":
				var army: Array = g.at(s.active,3+s.active if s.order.at!=1 else 2*s.active)
				if army.size()>0 and (s.order.at!=1 or (army.size()>1 and g.control(1)==-1)):
					emit_step(g,cmds,[3,army[0].id,0,0])
				else: emit_step(g,cmds,[4,0,0,0])
		assert(s.phase=="score")
		if s.winner<0:
			var chooser: int = g.first_chooser()
			emit_step(g,cmds,[5,1 if chooser==0 else 0,0,0],false)
			emit_step(g,cmds,[5,chooser,-1 if chooser<0 else (s.round_number+n)%2,0])
	assert(s.winner==n%2)
	output.store_line("E")
	return cmds

func _initialize() -> void:
	output=FileAccess.open(ProjectSettings.globalize_path("res://")+"../.playtest/native-map/games.txt",FileAccess.WRITE)
	assert(output!=null)
	var games := []
	var elapsed := 0
	for key in range(1,500):
		var g = Rules.new(10,key,true)
		if g.state.draft.any(func(x):return x in EXCLUDED): continue
		if titles.is_empty():
			titles=g.state.cards.keys()
			output.store_line("T "+"|".join(titles))
		var cmds := record_game(g,games.size(),key)
		games.append([key,cmds])
		if games.size()==16: break
	assert(games.size()==16)
	output.close()
	for trial in 6:
		elapsed=0
		for pair in games:
			var g = Rules.new(10,pair[0],true)
			var start := Time.get_ticks_usec()
			for cmd in pair[1]: apply_cmd(g,cmd)
			elapsed+=Time.get_ticks_usec()-start
			assert(g.state.winner>=0)
		print("GODOT_US ",elapsed)
	print("PASS native map oracle")
	quit()
