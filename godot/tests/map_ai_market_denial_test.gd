extends SceneTree
## Synthetic tactical controls, never strength evidence. The two positions
## differ in public tokens AND the one remaining refill. Compare immediate
## resale with passing to isolate denial without any Yard benefit in battle.
const Rules = preload("res://map_rules.gd")
const AI = preload("res://map_ai.gd")
const Search = preload("res://map/ai_search.gd")
const World = preload("res://map/ai_world.gd")
const Memory = preload("res://map/battle_memory.gd")
const YARD := "Training Yard"
const FARM := "Wind Farm"
const SWORD := "Zweihander"
const MOUNT := "Dread-Mount"
const HARVESTER := "Moisture Harvester"
var failures := 0
var combats := 0

func check(ok: bool, label: String) -> void:
	if ok: return
	failures += 1
	printerr("FAIL market denial ",label)

func _position(seat: int, bad_refill: bool) -> Rules:
	return _fixture(seat,bad_refill,false)

func _no_buyer(seat: int) -> Rules:
	return _fixture(seat,false,true)

func _fixture(seat: int, bad: bool, spent: bool) -> Rules:
	var r := Rules.new(10,1849,false)
	var s := r.state
	var other := 1-seat
	var home: int = Rules.BASES[seat]
	var away: int = Rules.BASES[other]
	s.round_number = 9
	s.scores = [9,9]
	s.first = seat
	s.active = seat
	s.board.fields.push_front(s.board.fields.pop_back())
	check(s.board.fields[0].name == "Namak River" and s.board.fields[1].name == "Pipe Spigot","field order")
	var p: Dictionary = s.players[seat]
	var q: Dictionary = s.players[other]
	p.water = 0
	q.water = 2 if spent else 0
	p.units[0].at = 0
	p.units[1].at = 1
	p.arm = 2 if bad else 1
	# A second Shield also covers a deliberate token-first sacrifice.
	p.sh = p.arm
	q.units.clear()
	r.add_unit(other,"Drifter",2)
	var m := s.market
	check(MOUNT in m.unit_decks[2],"physical attacker")
	m.unit_decks[2].erase(MOUNT)
	var mount := r.add_unit(other,MOUNT,away)
	s.battle = {"armies":[[],[]]}
	s.battle.armies[other].append(mount)
	Memory.reveal(s,other,[away])
	s.battle.clear()
	# Artificial depletion. Only the shopper can infer the exact refill from
	# its own discard, the visible row and the previously revealed Mount.
	for deck in m.unit_decks:
		p.discard.append_array(deck)
		deck.clear()
	var pool: Array = m.stock + m.row
	m.row = [YARD,"Altar of Sublimation","Heirloom Blade","Heirloom Blade"]
	m.stock = [SWORD if bad else FARM]
	for title in m.row + m.stock:
		check(title in pool,"physical " + title)
		pool.erase(title)
	p.discard.append_array(pool)

	# The defender has one automatic home Produce left after this Shop.
	# The rival exposes both River and base. Exhausted Produces force a Shop
	# at home and Mobilize at the River, but either order can go first.
	var rival := ["Produce","Mobilize","Shop","Shop"] if spent else ["Shop","Mobilize","Produce","Produce"]
	for i in 4:
		check(r.place_order(seat,["Produce","Shop","Produce","Shop"][i],1 if i == 3 else home),"own prefix")
		check(r.place_order(other,rival[i],0 if i == 1 else away),"rival prefix")
	for at in [1,away,home,away]:
		check(r.reveal(at),"legal reveal")
		if s.phase == "shop": r.finish_order()
	check(s.active == seat and r.reveal(home) and s.phase == "shop" and m.ready(),"ordinary Shop")
	check(p.water == 2 and q.water == 2,"both have two Water")
	check(Search.choices(r,true) == [["buy",0,-1],["buy",4,-1],["pass"]],"same opening options")
	return r

func _known(r: Rules, seat: int, spent: bool) -> void:
	var other := 1-seat
	var away: int = Rules.BASES[other]
	var left: Dictionary = r.state.unrevealed_orders[other]
	check(left["Shop" if spent else "Produce"] == 0,"public spent copies")
	for k in [977,2953,4229]:
		var w := World.sample(r.state,k,seat)
		var reserve := w.board.at(other,away)
		check(reserve.size() == 1 and reserve[0].name == MOUNT,"public attacker memory")
		check(w.market.stock == r.state.market.stock,"only possible refill")
		check(w.board.stacks[away].back().action == ("Produce" if spent else "Shop"),"deducible home order")
		if not spent: check(w.board.stacks[0].back().action == "Mobilize","deducible River order")

func _buy(r: Rules, title: String) -> void:
	var slot := r.shop_offers().find(title)
	check(slot >= 0 and r.buy(slot),"buy " + title)

func _close(r: Rules, title: String, sell := false) -> void:
	if title != "":
		_buy(r,title)
		if sell: check(r.sell_support(0,title),"legal immediate sale")
	r.finish_order()

func _reply(r: Rules, seat: int) -> void:
	check(r.state.active == 1-seat and r.exposed(1-seat) == [0,Rules.BASES[1-seat]],"two available reveals")
	check(r.reveal(Rules.BASES[1-seat]) and r.state.phase == "shop","Shop before invasion")

# Enumerate both orders and every allocation, including withheld tokens.
# These armies have at most two bodies and a sole weapon only on a lone Mount.
func _lineups(r: Rules, seat: int) -> Array:
	var p: Dictionary = r.state.players[seat]
	var pool: Array = r.state.battle.armies[seat]
	var bonus := r.battle_bonuses(seat)
	var arm: int = p.arm + bonus.arm
	var sh: int = p.sh + bonus.sh
	var result := []
	check(pool.size() in [1,2] and (p.gear.is_empty() or (p.gear == [SWORD] and pool.size() == 1)),"small formation")
	for first in pool.size():
		var front: Dictionary = pool[first]
		for a in range(arm,-1,-1):
			for b in range(sh,-1,-1):
				var head := {"name":front.name,"map_id":front.id,"arm":a,"sh":b}
				if pool.size() == 1:
					if not p.gear.is_empty() and a+b == 0: result.append([head.merged({"gear":SWORD})])
					result.append([head])
					continue
				var back: Dictionary = pool[1-first]
				for x in arm-a+1:
					for y in sh-b+1:
						result.append([head,{"name":back.name,"map_id":back.id,"arm":x,"sh":y}])
	return result

func _score(r: Rules, winner: int, label: String) -> void:
	var s := r.state
	check(s.phase == "score" and s.winner == winner and s.scores[winner] == 11 and s.scores[1-winner] == 10,label + str(s.scores))

func _attack(r: Rules, seat: int, winner: int, early := false) -> void:
	var other := 1-seat
	check(r.state.active == other and r.reveal(0) and r.state.phase == "move","invade")
	var army := r.origins(other,0)
	check(army.size() == 1 and army[0].name == MOUNT and r.move([army[0].id]),"only invader")
	if failures: return
	var fixed: Array = _lineups(r,winner).front()
	for answer in _lineups(r,1-winner):
		var probe := Rules.new(10,1,false,World.fork(r.state))
		var decks := [[],[]]
		decks[winner] = fixed.duplicate(true)
		decks[1-winner] = answer.duplicate(true)
		var result := probe.enter_battle(decks,false)
		probe.finish_battle(result.battle)
		if early:
			check(probe.reveal(Rules.BASES[seat]),"forced Produce after early fight")
			check(probe.reveal(Rules.BASES[other]) and probe.state.phase == "shop","too late to buy")
			probe.finish_order()
		_score(probe,winner,"combat ")
		combats += 1
		if failures: return

func _controls(seat: int, bad: bool) -> void:
	var source := _position(seat,bad)
	_known(source,seat,false)
	var world := World.sample(source.state,977,seat)
	var other := 1-seat
	var start := combats
	for choice in ["",HARVESTER,YARD]:
		for sell in ([false] if choice == "" else [false,true]):
			var r := Rules.new(10,1,false,World.fork(world))
			_close(r,choice,sell)
			check((YARD in r.state.market.row) == (choice != YARD),"only Yard purchase removes Yard")
			if choice == YARD: check(r.state.market.row.back() == (SWORD if bad else FARM),"deduced refill appears")
			_reply(r,seat)
			var reply_world := World.sample(r.state,1793,other)
			check(reply_world.unrevealed_orders[seat]["Shop"] == 0 and reply_world.board.stacks[Rules.BASES[seat]].back().action == "Produce","last opponent home order publicly forced")
			if failures: return
			var options := ["",HARVESTER,(SWORD if bad else FARM) if choice == YARD else YARD]
			for buy in options:
				var q := Rules.new(10,1,false,World.fork(r.state))
				_close(q,buy)
				check(q.state.active == seat and q.exposed(seat) == [Rules.BASES[seat]] and q.reveal(Rules.BASES[seat]),"automatic Produce")
				var won: bool = buy == SWORD or (buy == YARD and not bad)
				_attack(q,seat,other if won else seat)
				if failures: return
	# Selling the lone Mount reopens a final singleton draw. Rebuying it
	# spends all three Water and cannot smuggle in an extra upgrade.
	var resale := Rules.new(10,1,false,World.fork(world))
	_close(resale,"")
	_reply(resale,seat)
	check(resale.sell(resale.at(other,Rules.BASES[other])[0].id) and resale.draw_units(other,3),"sell and redraw")
	_close(resale,MOUNT)
	check(resale.reveal(Rules.BASES[seat]),"forced Produce")
	_attack(resale,seat,seat)
	var early := Rules.new(10,1,false,World.fork(world))
	_close(early,"")
	_attack(early,seat,seat,true)
	print("DENIAL_CONTROLS ",JSON.stringify([seat,bad,combats-start]))

func _diagnose(r: Rules, label: String) -> void:
	var ai := AI.new("hard")
	ai.use_tree = true
	var actor := r.state.active
	var choices := Search.choices(r,true)
	var offers := r.shop_offers()
	var chosen := ai._choose(r)
	check(chosen in choices and choices == ai.last_report.map(func(row): return row.action),"complete menu")
	var rows := []
	for row in ai.last_report:
		check(row.invalid == 0 and row.samples == row.terminal + row.unresolved and row.samples > 0,"real samples")
		rows.append([row.action,row.wins,row.samples,row.unresolved])
	print("DENIAL_ROOT ",JSON.stringify([actor,label,offers,chosen,rows]))

func _initialize() -> void:
	var controls := "--controls" in OS.get_cmdline_user_args()
	for seat in 2:
		for bad in [false,true]:
			_controls(seat,bad)
			if failures: break
			if controls: continue
			var tag := "trap" if bad else "deny"
			_diagnose(_position(seat,bad),tag)
			for remove in [false,true]:
				var reply := _position(seat,bad)
				_close(reply,YARD if remove else "",remove)
				_reply(reply,seat)
				_diagnose(reply,tag + (" after sale" if remove else " after pass"))
		if failures: break
		var none := _no_buyer(seat)
		_known(none,seat,true)
		if not controls: _diagnose(none,"no Shop remaining")
		_close(none,"")
		for at in [Rules.BASES[1-seat],Rules.BASES[seat]]: check(none.reveal(at),"Produce only")
		# Only the acting attacker knows its remaining River order here.
		var last := World.sample(none.state,977,1-seat)
		_attack(Rules.new(10,1,false,last),seat,seat)
		if failures: break
	if not failures: print("PASS market denial controls, no-buyer and attack-first. AI choices are diagnostic only.")
	quit(int(failures > 0))
