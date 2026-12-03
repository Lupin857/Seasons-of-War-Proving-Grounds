extends RefCounted

const DRIFTER = "Drifter"
const HARVESTER = "Moisture Harvester"
const WORKSHOP = "Mobile Workshop"
const BLESSING = "Dowser's Blessing"
const ALTAR = "Altar of Sublimation"
const ROLES = ["Offense", "Defense"]
const BattleFlow = preload("res://battle_flow.gd")

var cards: Dictionary = {}
var g: Dictionary = {}
var rng = RandomNumberGenerator.new()

func _load_catalog():
	if not cards.is_empty():
		return
	var catalog = JSON.parse_string(FileAccess.get_file_as_string("res://catalog.json"))
	for group in ["units", "buildings", "miracles"]:
		for internal in catalog[group]:
			var d: Dictionary = catalog[group][internal].duplicate(true)
			d.group = group
			if not cards.has(d.name) or int(d.get("n", 0)) > 0:
				cards[d.name] = d

func setup(raid: bool = false, miracles: bool = false, seed_value: int = 0, refill: bool = true, battle_miracles: bool = false):
	_load_catalog()
	if seed_value:
		rng.seed = seed_value
	else:
		rng.randomize()
	g = {"version":1, "round":0, "turn":0, "first":0, "raid":raid, "miracles":miracles and not raid,
		"refill":refill, "battle_miracles":battle_miracles and miracles and not raid, "done":true, "serial":0, "decks":[[], []], "market":[], "discard":[], "players":[]}
	for n in cards:
		var d = cards[n]
		if d.group == "miracles":
			if g.miracles and ((g.battle_miracles and n not in ["Mill","Restock"]) or (not g.battle_miracles and not d.has("bat"))):
				for row in 2:
					for copy in int(d.get(["u","b"][row], 0)):
						g.decks[row].append(n)
		elif not (raid and n in ["Pack Beasts", "Cathedral"]):
			var row = 0 if d.group == "units" else 1
			for copy in int(d.get("n", 0)):
				g.decks[row].append(n)
	for deck in g.decks:
		for i in range(deck.size()-1, 0, -1):
			var j = rng.randi_range(0,i)
			var tmp = deck[j]
			deck[j] = deck[i]
			deck[i] = tmp
	for i in 2:
		g.players.append({"water":0, "owned":{}, "caravan":{}, "roster":{"Offense":{}, "Defense":{}},
			"history":[], "miracles":[], "frozen":[], "peek":{}, "blessings":{}, "armed":false})
	next_shop()

func _value(p, n, key = "lv") -> int:
	var level = int(p.owned.get(n, 0))
	if level < 1:
		return 0
	var values = cards[n].get(key, [])
	return 0 if values.is_empty() else int(values[mini(level, values.size())-1])

func _income(p) -> int:
	var farms = int(p.owned.get(HARVESTER, 0))
	return maxi(0, 3 + farms + _value(p, "Wind Farm") + _value(p, ALTAR) - _value(p, "Sellsword", "v") + (_value(p,"Dew Collector","v") if farms else 0))

func _buys(p) -> int:
	return maxi(0, 4-int(p.base_used)) + maxi(0, _value(p,WORKSHOP)-int(p.workshop_used)) + int(p.favor)

func _change(counts, n, delta):
	var count = int(counts.get(n,0)) + delta
	if count <= 0:
		counts.erase(n)
	else:
		counts[n] = count

func _slots(p) -> int:
	return p.caravan.size() + maxi(0,int(p.caravan.get(HARVESTER,0))-1)

func _max_level(n) -> int:
	var d = cards[n]
	return d.get("p", d.get("lv", [1])).size()

func _attachments(p) -> Array:
	var result = []
	for n in p.caravan:
		if n != HARVESTER and p.caravan[n] < _max_level(n):
			result.append(n)
	return result

func _altar_options(p) -> Array:
	var options = []
	var cost = -1
	if p.owned.has(ALTAR):
		for n in p.owned:
			if cards[n].group != "units" or cards[n].get("token",false):
				continue
			if cards[n].c > cost:
				cost = cards[n].c
				options.clear()
			if cards[n].c == cost:
				options.append(n)
	return options

func next_shop(last_battle_winner: int = -1) -> bool:
	if not g.get("done", false):
		return false
	g.round += 1
	if g.round == 1:
		g.first = rng.randi_range(0,1)
	elif last_battle_winner in [0,1]:
		g.first = 1-last_battle_winner
	else:
		g.first = 1-g.first
	g.turn = g.first
	g.done = false
	for p in g.players:
		for n in [DRIFTER,"Mercenary"]:
			p.owned.erase(n)
			for role in ROLES:
				p.roster[role].erase(n)
		p.water += _income(p)
		p.merge({"base_used":0, "workshop_used":0, "favor":0, "field_used":0, "passed":false,
			"bought":[], "fence_used":false, "transferred":false, "writ":0, "writ_ids":[]}, true)
		p.altar = _altar_options(p)
		if p.altar.size() == 1:
			_sacrifice(p, p.altar[0])
	_fill_rows(g.round == 1)
	return true

func _new_offer(n, row, slot, source, id = "") -> Dictionary:
	if id == "":
		g.serial += 1
		id = "card-%s" % g.serial
	return {"id":id, "name":n, "row":row, "slot":slot, "side":false, "source":source, "miracles":[], "pair":[]}

func _peek_names(row, count, opening = false, skipped = []) -> Array:
	var deck = g.decks[row]
	var result = []
	var bypass = []
	while not deck.is_empty() and result.size() < count:
		var n = deck.pop_back()
		if cards[n].group == "miracles":
			bypass.append(n)
		elif opening and int(cards[n].c) not in [1,2]:
			skipped.append(n)
		else:
			result.append(n)
	for n in bypass:
		deck.push_front(n)
	return result

func _deal(row, slot, opening = false, skipped = []) -> bool:
	var deck = g.decks[row]
	var miracles = []
	while not deck.is_empty():
		var n = deck.pop_back()
		if cards[n].group == "miracles":
			miracles.append(n)
		elif opening and int(cards[n].c) not in [1,2]:
			skipped.append(n)
		else:
			var offer = _new_offer(n,row,slot,"display")
			offer.miracles = miracles
			var extra = 0
			for m in miracles:
				extra += int(cards[m].get("cov",0))
			if extra:
				offer.pair = _peek_names(row,extra,opening,skipped)
			g.market.append(offer)
			return true
	for m in miracles:
		deck.push_front(m)
	return false

func _fill_rows(opening = false):
	for row in 2:
		var skipped = []
		var used = {}
		for o in g.market:
			if o.row == row:
				used[o.slot] = true
		var slot = 0
		while used.size() < 5:
			while used.has(slot):
				slot += 1
			if not _deal(row,slot,opening and row == 0,skipped):
				break
			used[slot] = true
		for n in skipped:
			g.decks[row].push_front(n)

func _supply() -> Array:
	return [_new_offer(DRIFTER,0,5,"supply","drifter"), _new_offer(HARVESTER,1,5,"supply","harvester")]

func _sources(p) -> Array:
	var result = g.market + _supply() + p.frozen
	for pool in p.peek.values():
		result += pool.cards
	if p.owned.has("Scrapyard"):
		var seen = {}
		for n in g.discard:
			if p.owned.has(n) and not seen.has(n) and cards[n].group != "miracles":
				seen[n] = true
				result.append(_new_offer(n,0 if cards[n].group == "units" else 1,-1,"discard","discard-"+n))
	return result

func _price(p,o) -> int:
	var n = o.name
	var total = 0 if n == DRIFTER and p.owned.has("Ration Line") else int(cards[n].c)
	var supports = 1 if cards[n].group == "buildings" and not cards[n].get("gear",false) else 0
	for m in o.miracles:
		total += int(cards[m].s)
	for extra in o.pair:
		total += int(cards[extra].c)
		if cards[extra].group == "buildings" and not cards[extra].get("gear",false):
			supports += 1
	if supports and _value(p,WORKSHOP) and not cards[n].get("gear",false):
		total = maxi(supports,total-supports)
	if not o.miracles.is_empty():
		total -= _value(p,"Chapel")
	if o.source == "discard":
		return 0
	if o.source == "fence":
		total -= int(p.owned.get("The Fence",0))
	if p.armed:
		total -= int(cards["Patronage"].disc)
	return maxi(0,total)

func _acquire_reason(p,n,role) -> String:
	if n in [DRIFTER,"Mercenary"] and not (g.raid and n != DRIFTER):
		return ""
	if cards[n].group == "units" and g.raid:
		var roster = p.roster[role]
		if int(roster.get(n,0)) >= _max_level(n):
			return "Already at highest level in " + role
		if not roster.has(n) and _role_size(roster) >= 5:
			return role + " deck is full"
		return ""
	if cards[n].get("gear",false):
		return ""
	if n == BLESSING:
		return "Choose a support below its highest level" if _attachments(p).is_empty() else ""
	if n != HARVESTER and int(p.owned.get(n,0)) >= _max_level(n):
		return "Already at highest level"
	if cards[n].group == "buildings" and (n == HARVESTER or not p.owned.has(n)) and _slots(p) >= 5:
		return "Caravan is full"
	return ""

func _grant(p,n,role,attachment):
	if n == BLESSING:
		if attachment not in _attachments(p):
			attachment = _attachments(p)[0]
		_change(p.blessings,attachment,1)
		n = attachment
	_change(p.owned,n,1)
	if cards[n].group == "buildings" and not cards[n].get("gear",false):
		_change(p.caravan,n,1)
	elif g.raid and cards[n].group == "units" and n != DRIFTER:
		_change(p.roster[role],n,1)

func _role_size(roster) -> int:
	return roster.size() - int(roster.has("Mercenary"))

func _quote(p,o,role,attachment) -> String:
	var names = [o.name] + o.pair
	var check = p.duplicate(true) if names.size() > 1 else p
	for n in names:
		var why = _acquire_reason(check,n,role)
		if why != "":
			return why
		if names.size() > 1:
			_grant(check,n,role,attachment)
	if int(p.field_used) + names.count(HARVESTER) > 1:
		return "One Moisture Harvester per Shop"
	if _buys(p) == 0:
		return "No buys left this Shop"
	var missing = _price(p,o) - int(p.water)
	return "Need %d more Water" % missing if missing > 0 else ""

func _action(kind,id,label,n="",why="",extra={}) -> Dictionary:
	var a = {"kind":kind,"id":id,"label":label,"name":n,"enabled":why == "","reason":why}
	a.merge(extra)
	return a

func actions() -> Array:
	var out = []
	if g.is_empty() or g.done:
		return out
	var p = g.players[g.turn]
	if not p.altar.is_empty():
		for n in p.altar:
			out.append(_action("ability","altar-"+n,"Discard " + n + " for Altar",n,"",{"effect":"altar"}))
		return out
	if p.writ > 0:
		for o in g.market:
			if o.id in p.writ_ids:
				out.append(_action("ability","writ-"+o.id,"Discard " + o.name,o.name,"",{"effect":"writ","offer_id":o.id}))
		out.append(_action("ability","finish-writ","Finish Discard Writ","","",{"effect":"finish_writ"}))
		return out
	for o in _sources(p):
		var roles = ROLES if g.raid and o.row == 0 and o.name != DRIFTER else [""]
		var targets = _attachments(p) if o.name == BLESSING else []
		if targets.is_empty():
			targets = [""]
		for role in roles:
			for attachment in targets:
				var label = "Buy " + o.name
				if not o.pair.is_empty():
					label += " + " + ", ".join(o.pair)
				if role != "":
					label += " for " + role
				if attachment != "":
					label += " for " + attachment
				if o.source in ["fence","vision","discard","frozen"]:
					label += " (" + o.source.capitalize() + ")"
				var a = _action("buy","buy-"+o.id+"|"+role+"|"+attachment,label,o.name,_quote(p,o,role,attachment))
				a.merge({"price":_price(p,o),"offer_id":o.id,"source":o.source,"role":role,"attachment":attachment})
				out.append(a)
	for n in p.owned:
		if n in [DRIFTER, ALTAR]:
			continue
		var roles = ROLES if g.raid and cards[n].group == "units" else [""]
		for role in roles:
			if role != "" and not p.roster[role].has(n):
				continue
			var suffix = " from "+role if role != "" else ""
			out.append(_action("sell","sell-"+n+role,"Sell "+n+suffix,n,"",{"role":role,"price":_sale_price(p,n)}))
			if role != "":
				var dest = "Defense" if role == "Offense" else "Offense"
				var why = ""
				if p.transferred:
					why = "Transfer already used this Shop"
				elif p.roster[dest].has(n) and p.owned[n] > _max_level(n):
					why = "Merged stack exceeds its highest level"
				elif not p.roster[dest].has(n) and n != "Mercenary" and _role_size(p.roster[dest]) >= 5:
					why = dest+" deck is full"
				out.append(_action("transfer","move-"+n+dest,"Move "+n+" to "+dest,n,why,{"role":role,"dest":dest,"price":0}))
	for effect in ["fence","vision"]:
		var title = "The Fence" if effect == "fence" else "Vision"
		if (effect == "fence" and p.owned.has(title) and not p.fence_used) or (effect == "vision" and title in p.miracles and not p.peek.has(effect)):
			for row in 2:
				out.append(_action("ability",effect+str(row),title+" · look at "+["units","supports"][row],title,"",{"effect":effect,"row":row}))
	for n in ["Divine Favor","Patronage","Upheaval","Freeze"]:
		if n not in p.miracles:
			continue
		if n == "Freeze":
			for o in g.market:
				out.append(_action("ability","freeze-"+o.id,"Freeze "+o.name,n,"",{"effect":"freeze","offer_id":o.id}))
		else:
			var label = "Take back Patronage" if n == "Patronage" and p.armed else "Play "+n
			out.append(_action("ability","play-"+n,label,n,"",{"effect":n}))
	out.append(_action("pass","pass","Pass"))
	return out

func _sale_price(p,n) -> int:
	return 1 if n == "The Bazaar" and int(p.owned[n]) == 1 else 1+_value(p,"The Bazaar")

func _find_offer(p,id) -> Dictionary:
	for o in _sources(p):
		if o.id == id:
			return o
	return {}

func _close_peek(p, source):
	var pool = p.peek[source]
	for o in pool.cards:
		if source == "fence":
			g.discard.append(o.name)
		else:
			g.decks[pool.row].push_front(o.name)
	p.peek.erase(source)

func _spend_miracle(p,n):
	p.miracles.erase(n)
	g.discard.append(n)

func _remove_owned(p,n,role):
	_change(p.owned,n,-1)
	if p.caravan.has(n):
		_change(p.caravan,n,-1)
	elif role != "":
		_change(p.roster[role],n,-1)

func _sacrifice(p,n):
	var role = ""
	if g.raid:
		role = "Offense" if p.roster.Offense.has(n) else "Defense"
	_remove_owned(p,n,role)
	g.discard.append(n)
	p.altar.clear()

func _market_rows() -> Array:
	var ordered = []
	for row in 2:
		for o in g.market:
			if o.row == row:
				ordered.append(o)
	return ordered

func _discard_offer(o):
	g.discard.append(o.name)
	g.discard.append_array(o.pair)
	g.discard.append_array(o.miracles)
	g.market.erase(o)

func _advance():
	if g.players[0].passed and g.players[1].passed:
		g.done = true
		for p in g.players:
			for source in p.peek.keys():
				_close_peek(p,source)
		for o in _market_rows():
			if o.side:
				_discard_offer(o)
			else:
				o.side = true
	elif not g.players[1-g.turn].passed:
		g.turn = 1-g.turn

func _buy(p,a):
	var o = _find_offer(p,a.offer_id)
	p.water -= a.price
	if p.armed:
		_spend_miracle(p,"Patronage")
		p.armed = false
	if p.base_used < 4:
		p.base_used += 1
	elif p.workshop_used < _value(p,WORKSHOP):
		p.workshop_used += 1
	else:
		p.favor -= 1
	match o.source:
		"display": g.market.erase(o)
		"frozen": p.frozen.erase(o)
		"discard": g.discard.erase(o.name)
		"fence","vision":
			p.peek[o.source].cards.erase(o)
			_close_peek(p,o.source)
	for n in [o.name]+o.pair:
		_grant(p,n,a.role,a.attachment)
		p.bought.append(n)
		p.history.append(n)
		if n == HARVESTER:
			p.field_used += 1
	var restock = 0
	for m in o.miracles:
		var d = cards[m]
		if d.has("cash"):
			p.water += int(d.cash)
		elif d.has("writ"):
			p.writ += int(d.writ)
		elif d.has("mill"):
			g.discard.append_array(_peek_names(0,int(d.mill)))
		elif d.has("rst"):
			restock += int(d.rst)
		elif not d.has("cov"):
			p.miracles.append(m)
			continue
		g.discard.append(m)
	p.writ_ids = g.market.map(func(x): return x.id) if p.writ else []
	for i in restock:
		var slot = o.slot if i == 0 and o.source == "display" else _free_slot(o.row)
		_deal(o.row,slot)
	if o.source == "display":
		if p.writ:
			p.deferred_refill = [o.row,o.slot]
		else:
			_refill(o.row,o.slot)
	if not p.writ:
		_advance()

func _refill(row,slot):
	if not g.get("refill",true):
		return
	var count = 0
	for o in g.market:
		if o.row == row:
			if o.slot == slot:
				return
			count += 1
	if count < 5 and _deal(row,slot):
		var fresh = g.market.pop_back()
		for i in g.market.size():
			var other = g.market[i]
			if other.row == row and other.slot > slot:
				g.market.insert(i,fresh)
				return
		g.market.append(fresh)

func _finish_writ(p):
	p.writ = 0
	p.writ_ids = []
	if p.has("deferred_refill"):
		_refill(p.deferred_refill[0],p.deferred_refill[1])
		p.erase("deferred_refill")

func _free_slot(row) -> int:
	var used = {}
	for o in g.market:
		if o.row == row:
			used[int(o.slot)] = true
	var slot = 0
	while used.has(slot):
		slot += 1
	return slot

func _ability(p,a):
	match a.effect:
		"altar": _sacrifice(p,a.name)
		"writ":
			var o = _find_offer(p,a.offer_id)
			_discard_offer(o)
			_deal(o.row,o.slot)
			p.writ -= 1
			if p.writ == 0:
				_finish_writ(p)
		"finish_writ": _finish_writ(p)
		"Divine Favor":
			_spend_miracle(p,a.name)
			p.favor += int(cards[a.name].fav)
		"Patronage": p.armed = not p.armed
		"Upheaval":
			_spend_miracle(p,a.name)
			for o in _market_rows():
				_discard_offer(o)
			_fill_rows()
		"freeze":
			_spend_miracle(p,"Freeze")
			var o = _find_offer(p,a.offer_id)
			g.market.erase(o)
			o.source = "frozen"
			o.slot = -1
			p.frozen.append(o)
			_advance()
		"fence","vision":
			var count = _value(p,"The Fence")
			if a.effect == "vision":
				_spend_miracle(p,"Vision")
				count = int(cards.Vision.vis)
			else:
				p.fence_used = true
			var pool = {"row":a.row,"cards":[]}
			for n in _peek_names(a.row,count):
				pool.cards.append(_new_offer(n,a.row,-1,a.effect))
			p.peek[a.effect] = pool

func act(id: String) -> Dictionary:
	var chosen = {}
	for a in actions():
		if a.id == id:
			if not a.enabled:
				return {"ok":false,"reason":a.reason}
			chosen = a
			break
	if chosen.is_empty():
		return {"ok":false,"reason":"Action is no longer available"}
	var who = g.turn
	var p = g.players[who]
	match chosen.kind:
		"buy": _buy(p,chosen)
		"pass":
			p.passed = true
			_advance()
		"sell":
			var n = chosen.name
			var back = n
			if int(p.blessings.get(n,0)) > 0:
				_change(p.blessings,n,-1)
				back = BLESSING
			_remove_owned(p,n,chosen.role)
			if back != HARVESTER:
				g.discard.append(back)
			p.water += chosen.price
		"transfer":
			var n = chosen.name
			p.roster[chosen.role].erase(n)
			p.roster[chosen.dest][n] = p.owned[n]
			p.transferred = true
			_advance()
		"ability": _ability(p,chosen)
	var event = chosen.duplicate(true)
	event.merge({"ok":true,"who":who,"offer_id":"","price":0})
	return event

func snapshot() -> Dictionary:
	if g.is_empty():
		return {}
	var p = g.players[g.turn]
	var players = g.players.duplicate(true)
	for v in players:
		v.buys = _buys(v)
		v.income = _income(v)
		v.slots = _slots(v)
		# Both physical piles show retained units and gear. The most recent
		# copies are displayed on top, as in the original Bazaar.
		var remaining = v.owned.duplicate()
		for support in v.caravan:
			remaining.erase(support)
		var recent = []
		for i in range(v.bought.size()-1,-1,-1):
			var n = v.bought[i]
			if remaining.has(n):
				recent.push_front(n)
				_change(remaining,n,-1)
		var deck = []
		var history = v.get("history",[])
		for i in range(history.size()-v.bought.size()-1,-1,-1):
			var n = history[i]
			if remaining.has(n):
				deck.push_front(n)
				_change(remaining,n,-1)
		for n in remaining:
			for i in int(remaining[n]):
				deck.push_front(n)
		v.shop_purchases = v.bought
		v.bought = recent
		v.deck = deck
	var offers = []
	for original in g.market + _supply():
		var o = original.duplicate(true)
		o.price = _price(p,o)
		offers.append(o)
	return {"round":g.round,"turn":g.turn,"first":g.first,"done":g.done,"raid":g.raid,"miracles":g.miracles,"target":BattleFlow.target(g),
		"refill":g.get("refill",true),"battle_miracles":g.get("battle_miracles",false),"offers":offers,"players":players,"discard":g.discard.duplicate(),"deck_counts":[g.decks[0].size(),g.decks[1].size()]}

func ai_action() -> String:
	var best = "pass"
	var score = 0.0
	if g.done:
		return ""
	var p = g.players[g.turn]
	for a in actions():
		if not a.enabled:
			continue
		var value = -1.0
		if a.kind == "buy":
			var n = a.name
			value = 3.0 + int(cards[n].c) - float(a.price)*0.4
			if n == DRIFTER:
				value = 0.15 if p.water >= 3 or a.price == 0 else -1.0
			elif n in [HARVESTER,"Wind Farm","Dew Collector"]:
				value += 3.0 if g.round <= 3 else -1.5
			elif cards[n].group == "units":
				value += 1.5 + mini(2,int(p.owned.get(n,0))) * 0.9
			elif n == ALTAR:
				value -= 3.0
			if a.role != "":
				value -= 0.25*_role_size(p.roster[a.role])
		elif a.kind == "ability":
			match a.effect:
				"altar","finish_writ": value = 10
				"fence","vision": value = 9 if _buys(p) > 0 else -1
				"Divine Favor": value = 9 if _buys(p) == 0 and p.water else -1
				"Patronage": value = 9 if not p.armed and _buys(p) else -1
		if value > score:
			score = value
			best = a.id
	return best

func ai_step() -> Dictionary:
	return act(ai_action())

func save_state() -> Dictionary:
	return {"game":g.duplicate(true),"random_state":str(rng.state)}

# Godot's JSON reader represents every number as a float. Game counters and slot
# IDs are integers, including when round-tripped through an external JSON save.
func _integer_state(value):
	if value is float:
		return int(value)
	if value is Array:
		return value.map(_integer_state)
	if value is Dictionary:
		var result = {}
		for key in value:
			result[key] = _integer_state(value[key])
		return result
	return value

func load_state(data: Dictionary) -> bool:
	_load_catalog()
	var state = _integer_state(data.get("game"))
	if not state is Dictionary or state.get("version") != 1 or state.get("players",[]).size() != 2 or not data.has("random_state"):
		return false
	if not state.get("turn") in [0,1] or not state.has_all(["decks","market","discard","raid","miracles","round","done","first","serial"]):
		return false
	for p in state.players:
		if not p is Dictionary or not p.has_all(["owned","caravan","roster","water","miracles","peek","frozen","blessings","armed","base_used","workshop_used","favor","field_used","passed","bought","fence_used","transferred","writ","writ_ids","altar"]):
			return false
	g = state.duplicate(true)
	for p in g.players:
		if not p.has("history"):
			p.history = p.bought.duplicate()
	rng.state = int(data.random_state)
	return true
