extends RefCounted

const REVEAL_ABILITIES = ["Sand Sailor", "Dowser Oracle", "Slinger", "Dowser Initiate", "Arsonist", "Namaki Fishmonger", "Scrap Cannon", "White Knight", "Scholar", "Foolish Wanderer"]
# Map vs. Rival prints its own card text (map_catalog.json); these lists follow it.
const MAP_REVEALS = ["Sand Sailor", "Dowser Oracle", "Slinger", "Dowser Initiate", "Arsonist", "Namaki Fishmonger", "Scrap Cannon",
	"Foolish Wanderer", "Namaki Spearfisher", "Outrider Drifter", "Novice Soldier", "Namaki Interceptor"]
const MAP_CHARGES = ["Ambusher", "Namaki Fishmonger", "Man-at-arms", "Sump Guardsman", "Namaki Warleader", "Sand Sailor",
	"Sump Underdog", "Twin Drifters", "Warden", "Dowser Oracle", "Dowser Evangelist", "Dread-Mount", "Challenger", "Fencer"]
# Gear that adds its value to the wearer's power.
const POWER_GEAR = ["Zweihander", "Lance", "Battle Axe", "Heirloom Blade"]
const BattleFlow = preload("res://battle_flow.gd")



var catalog: Dictionary
var sides: Array = []
var frames: Array = []
var lines: Array = []
var events: Array = []
var moves: Array = []
var notes: = {}
var units_by_id: = {}
var hits: Array = []
var spills: Array = []
var serial: = 0
var hushed: = [false, false]
var prefix: = ""
var map_mode: = false
# Quick mode skips the playback frames; the outcome is identical.
var quick: = false
# Powers at the start of a charge step, so both seats' Charge abilities compare
# the same numbers whichever seat resolves first.
var charge_powers: = {}
# Map mode: water each seat earns in this battle (Sellsword) and gear removed
# from play (Fencer), reported in the result.
var bounty: = [0, 0]

func resolve(game: Dictionary, formations: Array, cards: Dictionary) -> Dictionary:
	catalog = cards
	map_mode = game.get("map_mode", false)
	sides = []
	frames = []
	lines = []
	events = []
	moves = []
	notes = {}
	units_by_id = {}
	hits = []
	spills = []
	serial = 0
	hushed = [false, false]
	prefix = ""
	charge_powers = {}
	bounty = [0, 0]
	var attacker = game.get("raid_attacker", BattleFlow.attacker(game))
	for p in 2:
		var owned = game.players[p].caravan
		var defense = not game.raid or p != attacker
		var side = {"caravan": owned, "deck": [], "grave": [], "charge": null, "tail": [], "silence": 0, "revealed": -1,
			"label": game.get("labels", ["Player 1", "Player 2"])[p],
			"drill": _building(owned, "Ration Line") if defense else 0,
			"yard": _building(owned, "Study") if defense else 0,
			"infirmary": owned.has("Infirmary Tent") and defense,
			"treb": _building(owned, "Ballistae Wagon") if not game.raid or p == attacker else 0, "discarded": []}
		sides.append(side)
		for entry in formations[p]:
			if cards[entry.name].has("bat"):
				side.tail.append(entry.name)
			else:
				var u = _unit(entry, p)
				u.sp = side.tail
				side.tail = []
				side.deck.append(u)
	_surface()
	_frame("Battle miracles")
	for p in 2:
		var u = _top(p)
		if u:
			sides[p].revealed = u.uid
			lines.append("%s is revealed as the Vanguard." % _title(u))
	_frame("Battle start", true)
	for p in 2:
		if sides[p].drill:
			for u in sides[p].deck:
				if u.name == "Drifter":
					var previous = _level(u)
					u.tr = maxi(u.tr, sides[p].drill)
					var gained = _level(u) - previous
					_note("Ration Line", p, null, u)
					if gained: _event("buff", -1, u, gained, "+%d level" % gained)
					lines.append("Ration Line trains %s." % _title(u))
	for p in 2:
		var u = _top(p)
		if sides[p].yard and u:
			for k in sides[p].yard: _train(u, "Study")
			_give(u, "arm", 1, "Study")
	for p in 2:
		if sides[p].treb:
			_hit(_top(1 - p), sides[p].treb, null, "Ballistae Wagon", false, true, _at(sides[1 - p].deck, 1))
			_flush()
	_reveal_round([_top(0), _top(1)])
	_frame("Battle start abilities")
	prefix = "Start · "
	_casualties()
	for step in range(1, 301):
		if not _left(0) or not _left(1): break
		prefix = "Step %d · " % step
		_advance()
		_casualties()
		if not _left(0) or not _left(1): break
		if sides[0].charge and sides[1].charge:
			_fight()
			_casualties()
	var left = [_left(0), _left(1)]
	var winner = -1
	if left[0] and not left[1]: winner = 0
	elif left[1] and not left[0]: winner = 1
	var reason = "Both armies ran out at the same time." if not left[0] else "Stalemate after 300 steps."
	if winner >= 0:
		if map_mode: reason = "%s won with %d units remaining." % [sides[winner].label, left[winner]]
		else: reason = "%s ran out of units. %s has %d remaining." % [sides[1 - winner].label, sides[winner].label, left[winner]]
	lines.append(reason)
	prefix = ""
	_frame("Result", true)
	var result: = {"winner": winner, "reason": reason, "left": left, "frames": frames}
	if game.get("map_mode", false):
		result.map_survivors = [_in_play(0).map(_map_unit), _in_play(1).map(_map_unit)]
		# Final gear of every defeated unit (Heirloom Blade may have moved, Fencer discarded).
		result.map_defeated = [sides[0].grave.map(_map_unit), sides[1].grave.map(_map_unit)]
		result.map_discarded = [sides[0].discarded.duplicate(), sides[1].discarded.duplicate()]
		result.bounty = bounty.duplicate()
	return result

func _map_unit(unit: Dictionary) -> Dictionary:
	return {"map_id": unit.map_id, "gear": unit.gear, "extra": unit.extra.duplicate()}

func _building(owned, title) -> int:
	var count = owned.get(title,0)
	return int(catalog[title].lv[mini(count,catalog[title].lv.size())-1]) if count else 0

func _unit(entry, p):
	serial += 1
	var gear = entry.get("gear", "")
	var extra: Array = entry.get("extra", []).duplicate()
	var bare: bool = gear != "Zweihander" and not extra.has("Zweihander")
	var unit = {"uid": serial, "map_id": entry.get("map_id", -1), "name": entry.name, "owner": p, "copies": entry.get("copies", 1),
		"arm": entry.get("arm", 0) if bare else 0, "sh": entry.get("sh", 0) if bare else 0,
		"tr": entry.get("tr", 0), "gear": gear, "extra": extra, "dmg": 0, "copy": "", "failed": false, "sp": [], "wind": 0, "saves": 0,
		"lethal": false, "brawl": false, "balm": 0, "silenced": false, "last_hit": -1}

	units_by_id[serial] = unit
	return unit

func _drifter(p):
	return _unit({"name":"Drifter","tr":sides[p].drill},p)

func _at(a,i):
	return a[i] if i >= 0 and i < a.size() else null

func _top(p):
	return _at(sides[p].deck,0)

func _ahead(p):
	return sides[p].charge if sides[p].charge else _top(p)

func _back(p):
	return _top(p) if _top(p) else sides[p].charge

func _left(p):
	return sides[p].deck.size() + int(sides[p].charge != null)

func _key(u):
	return u.copy if u.copy else u.name

# The card whose printed text applies: none while Silenced (Namaki Interceptor).
func _ability(u):
	return "" if u.silenced else _key(u)

# Every gear on a unit: its one slot plus Master Swordsman's extra slots.
func _gear_list(u) -> Array:
	return ([u.gear] if u.gear else []) + u.extra

func _has(u, gear_name: String) -> bool:
	return u.gear == gear_name or u.extra.has(gear_name)

func _level(u):
	return mini(u.copies+u.tr,catalog[u.name].p.size())

func _value(u,field):
	var values = catalog[_key(u)].get(field,[])
	return int(values[mini(_level(u),values.size())-1]) if values else 0

func _power(u):
	var total = _value(u,"p")+u.arm
	if map_mode and _ability(u) == "Skeleton": total += sides[u.owner].grave.size()
	for g in _gear_list(u):
		if g in POWER_GEAR: total += int(catalog[g].lv[0])
	var side = sides[u.owner]
	var i = side.deck.find(u)
	var behind = _top(u.owner) if side.charge == u else (_at(side.deck,i+1) if i >= 0 else null)
	# Map: War Banner lifts only the allied charging unit ahead of its wearer.
	if behind and _has(behind, "War Banner") and (not map_mode or side.charge == u): total += int(catalog["War Banner"].lv[0])
	return total

func _title(u):
	return "%s’s %s" % [sides[u.owner].label,u.name]

func _snap(u):
	if not u: return null
	return {"uid":u.uid,"name":u.name,"copy":u.copy,"pow":_power(u),"lvl":_level(u),"dmg":u.dmg,
		"gear":u.gear,"extra":u.extra.duplicate(),"silenced":u.silenced,"arm":u.arm,"sh":u.sh,"tr":u.tr,"sp":u.sp.duplicate(),"sw":u.wind}

func _frame(label,force=false):
	if quick:
		lines = []
		events = []
		moves = []
		notes = {}
		return
	if not lines and notes.is_empty() and moves.is_empty() and not force: return
	var snap = []
	for side in sides:
		snap.append({"charge":_snap(side.charge),"deck":side.deck.map(_snap),"grave":side.grave.map(_snap),
			"tail":side.tail.duplicate(),"sil":side.silence})
	frames.append({"label":prefix+label,"kind":label,"lines":lines,"events":events,"moves":moves,"notes":notes.values(),"snap":snap})
	lines = []
	events = []
	moves = []
	notes = {}

func _move(u: Dictionary, kind: String, from: String, to: String, index := 0) -> void:
	moves.append({"uid":u.uid,"seat":u.owner,"kind":kind,"from":from,"to":to,"index":index})

# The source card identifies its own trigger only once in a step, even when
# several targets are hit. Gear and Shields are distinct sources on the wearer.
func _note(title,seat,unit=null,target=null):
	var kind = "unit" if unit and title==unit.name else "building"
	if title=="Shield": kind="shield"
	elif catalog.get(title,{}).get("gear",false): kind="gear"
	elif catalog.get(title,{}).has("bat"): kind="miracle"
	var uid = unit.uid if unit else -1
	var key = "%d/%d/%s/%s" % [seat,uid,kind,title]
	if not notes.has(key):
		var level = _level(unit) if kind=="unit" else maxi(1,int(sides[seat].caravan.get(title,1)))
		notes[key] = {"source":title,"uid":uid,"seat":seat,"level":level,"targets":[],"kind":kind,
			"copy":unit.copy if kind=="unit" else ""}
	if target and not notes[key].targets.has(target.uid): notes[key].targets.append(target.uid)

func _unit_note(u,target=null):
	_note(u.name,u.owner,u,target)

func _grant_note(source,from_uid,target):
	var unit = units_by_id.get(from_uid)
	if unit: _unit_note(unit,target)
	else: _note(source,target.owner,null,target)

func _event(kind,from_uid,target,value,label):
	events.append({"kind":kind,"from_uid":from_uid,"to_uid":target.uid,"value":value,"text":label})

func _give(u,kind,count,source,from_uid=-1):
	if not u or count <= 0: return
	if _has(u, "Zweihander"):
		_note("Zweihander",u.owner,u,u)
		lines.append("%s cannot receive tokens while holding Zweihander." % _title(u))
		return
	_grant_note(source,from_uid,u)
	u[kind] += count
	var token = "Might" if kind=="arm" else "Shield"
	_event("buff",from_uid,u,count,"+%d %s" % [count,token])
	lines.append("%s gives %s %d %s." % [source,_title(u),count,token])

func _train(u,source,from_uid=-1):
	if u: _grant_note(source,from_uid,u)
	if u and _level(u) < catalog[u.name].p.size():
		u.tr += 1
		_event("buff",from_uid,u,1,"+1 level")
		lines.append("%s trains %s to level %d." % [source,_title(u),_level(u)])

func _hit(u,amount,source,caption,attack=false,shieldbreak=false,spill=null,from_uid=-1):
	if u and amount > 0:
		hits.append({"u":u,"amount":amount,"source":source,"caption":caption,"attack":attack,"brk":shieldbreak,
			"spill":spill,"order":hits.size(),"from_uid":source.uid if source else from_uid})

func _flush():
	# Biggest hit on a unit consumes its first Shield; equal hits break Shields first.
	hits.sort_custom(func(a,b):
		if a.u.uid != b.u.uid: return a.u.uid < b.u.uid
		if a.amount != b.amount: return a.amount > b.amount
		if a.brk != b.brk: return a.brk
		return a.order < b.order)
	for h in hits:
		var remaining = _power(h.u)-h.u.dmg
		var dealt = _damage(h)
		if h.spill and remaining >= 0 and dealt > remaining:
			var spill = h.duplicate()
			spill.u = h.spill
			spill.from_uid = h.u.uid
			spill.overrun = true
			spill.amount = dealt-remaining
			spill.caption += " (Overrun)"
			spills.append(spill)
	hits = []

func _damage(h):
	var u = h.u
	var actor = h.source if h.source else units_by_id.get(h.from_uid)
	if h.get("overrun",false): actor=h.source
	if actor:
		if h.get("overrun",false) and h.attack and _has(actor,"Lance") and _ability(actor)!="Mounted Lancer":
			_note("Lance",actor.owner,actor,u)
		elif not h.attack or h.get("overrun",false) or (_ability(actor)=="Executioner" or (_ability(actor)=="Marksman" and h.source!=sides[actor.owner].charge)) or (not map_mode and _ability(actor)=="Sump Underdog" and h.amount>_power(actor)) or (_ability(actor)=="Assassin" and u!=sides[u.owner].charge) or (h.brk and _ability(actor)=="Shieldbreaker"):
			_unit_note(actor,u)
	elif h.caption.begins_with("Ballistae Wagon"): _note("Ballistae Wagon",1-u.owner,null,u)
	elif h.caption=="Ambush": _note("Ambush",1-u.owner,null,u)
	if h.brk and u.sh:
		if actor and _has(actor,"Battle Axe"): _note("Battle Axe",actor.owner,actor,u)
		lines.append("%s breaks %s’s Shields." % [h.caption,_title(u)])
		u.sh = 0
	if u.sh:
		u.sh -= 1
		_note("Shield",u.owner,u,u)
		_event("shield",h.from_uid,u,h.amount,"Blocked %d" % h.amount)
		lines.append("%s’s Shield blocks %s." % [_title(u),h.caption])
		return 0
	var amount = maxi(0,h.amount-(_value(u,"v") if _ability(u)=="Namaki Warrior" else 0))
	u.dmg += amount
	if amount and h.from_uid >= 0: u.last_hit = h.from_uid
	_event("hit",h.from_uid,u,amount,"−%d" % amount)
	lines.append("%s deals %d damage to %s." % [h.caption,amount,_title(u)])
	if amount and u.dmg < _power(u):
		if h.source and not u.lethal and (_ability(h.source)=="Executioner" or _has(h.source,"Poison Oil")):
			u.lethal = h.source.uid
		if h.attack and _ability(u)=="Brawler": u.brawl = true
		if h.attack and _has(u,"Healing Balm"): u.balm += mini(2,amount)
	return amount


func _revealed(p):
	var top = _top(p)
	return top if top and top.uid != sides[p].revealed else null

func _mark_reveals():
	var pair = [_revealed(0),_revealed(1)]
	for u in pair:
		if u:
			sides[u.owner].revealed = u.uid
			lines.append("%s is revealed." % _title(u))
	return pair

func _hush(pair):
	if map_mode:
		# Namaki Interceptor: as it is revealed, both enemy units lose their text
		# for the rest of the battle. Both seats' Interceptors act at once.
		var targets := []
		for p in 2:
			if pair[p] and _ability(pair[p]) == "Namaki Interceptor":
				targets.append([pair[p], sides[1 - p].charge, _top(1 - p)])
		for t in targets: _silence(t[0], [t[1], t[2]])
		return
	for p in 2:
		hushed[1 - p] = pair[p] if pair[p] and (_key(pair[p]) == "Interceptor" or (map_mode and _key(pair[p]) == "Namaki Interceptor")) else null
		if hushed[1 - p]:
			_unit_note(pair[p], sides[1 - p].charge)
			_unit_note(pair[p], _top(1 - p))
			lines.append("%s silences enemy Reveal and Charge abilities this step." % _title(pair[p]))

func _silence(source, targets: Array) -> void:
	for target in targets:
		if target and not target.silenced:
			target.silenced = true
			_unit_note(source, target)
			lines.append("%s silences %s." % [_title(source), _title(target)])

func _reveal_round(pair):
	for p in 2:
		var u = pair[p]
		if not u or not sides[p].deck.has(u): continue
		if sides[p].silence:
			sides[p].silence -= 1
			lines.append("%s’s Reveal is silenced." % _title(u))
			continue
		if hushed[p]:
			if not u.failed and _key(u) in REVEAL_ABILITIES and ( not map_mode or _key(u) != "Sand Sailor"): _unit_note(hushed[p], u)
			continue
		_reveal(u, p)
		if map_mode and _has(u, "Dowser's Blessing") and _can_reveal(u) and sides[p].deck.has(u):
			_note("Dowser's Blessing", p, u, u)
			_reveal(u, p)
		if map_mode and _has(u, "Buckler"): _give(u, "sh", int(catalog["Buckler"].lv[0]), "Buckler", u.uid)
		if _has(u, "War Drums") and not u.failed and sides[p].charge and _can_charge(sides[p].charge):
			_note("War Drums", p, u, sides[p].charge)
			for k in int(catalog["War Drums"].lv[0]): _charge(sides[p].charge, p)
	_flush()

func _can_reveal(u) -> bool:
	var key = _ability(u)
	if map_mode: return key in MAP_REVEALS or (u.name == "Foolish Wanderer" and not u.silenced)
	return (key in REVEAL_ABILITIES and ( not map_mode or key != "Sand Sailor")) or u.name == "Foolish Wanderer"

func _can_charge(u) -> bool:
	var key = _ability(u)
	if map_mode: return key in MAP_CHARGES
	return key in ["Ambusher", "Namaki Fishmonger", "Scholar", "Man-at-arms", "Recruiter", "Sump Guardsman", "Namaki Warleader"] or (map_mode and key == "Sand Sailor")

func _reveal(u, p):
	var c = sides[p].charge
	var deck = sides[p].deck
	var index = deck.find(u)
	if u.silenced: return
	if u.name == "Foolish Wanderer" and not u.copy and not u.failed:
		var target = _at(deck, index - 1)
		if not target: target = c if (c or map_mode) else _ahead(1 - p)
		_unit_note(u, target)
		if not target or (target.name == "Foolish Wanderer" and not target.copy):
			u.failed = true
			lines.append("%s finds nothing to copy." % _title(u))
		else:
			u.copy = _key(target)
			for note in notes.values():
				if note.uid == u.uid and note.kind == "unit": note.copy = u.copy
			lines.append("%s copies %s." % [_title(u), u.copy])
	if u.failed: return
	var v = _value(u, "v")
	var source = _title(u)
	if map_mode and _map_reveal(u, p, c, index, v, source): return
	match _key(u):
		"Slinger": _hit(_back(1 - p), _power(u) if map_mode else v, u, source)
		"Dowser Initiate": _give(c, "arm", v, source, u.uid)
		"Arsonist":
			_hit(sides[1 - p].charge, v, u, source)
			_hit(_top(1 - p), v, u, source)
		"Namaki Fishmonger": _hit(c, v, u, source)
		"Scrap Cannon":
			_hit(_ahead(1 - p), v, u, source, false, false, _at(sides[1 - p].deck, 0 if sides[1 - p].charge else 1))
		"White Knight": _give(deck[index - 1] if index > 0 else c, "sh", v, source, u.uid)
		"Dowser Oracle": _give(c, "sh", v, source, u.uid)
		"Sand Sailor":
			if map_mode: return
			_hit(_ahead(1 - p), v, u, source, false, true)
			if index >= 0 and deck.slice(index + 1).any( func(b): return _key(b) != "Sand Sailor"):
				deck.remove_at(index)
				deck.append(u)
				_move(u, "back", "deck", "deck_bottom", index)
				_unit_note(u, u)
				lines.append("%s moves to the back." % source)
		"Scholar":
			for k in v: _train(c, source, u.uid)

# Map vs. Rival Reveal abilities that differ from the Bazaar's. True when handled.
func _map_reveal(u, p, c, index, v, source) -> bool:
	match _key(u):
		"Dowser Initiate": _give(c, "arm", _power(u), source, u.uid)
		"Arsonist":
			_hit(sides[1 - p].charge, _power(u), u, source)
			_hit(_top(1 - p), _power(u), u, source)
		"Namaki Spearfisher": _hit(_ahead(1 - p), _power(u), u, source)
		"Dowser Oracle": _give(c, "sh", v, source, u.uid)
		"Novice Soldier":
			var ahead = _at(sides[p].deck, index - 1) if index > 0 else c
			if ahead: _give(u, "arm", _power(ahead) - _power(u), source, u.uid)
		"Sand Sailor": _hit(_ahead(1 - p), v, u, source)
		"Namaki Interceptor": _silence(u, [sides[1 - p].charge, _top(1 - p)])
		"Outrider Drifter":
			# Swap with the charging unit: it returns to the top of the deck as the
			# revealed unit (already revealed once, so its Reveal doesn't fire again).
			if not c or index != 0: return true
			var side = sides[p]
			side.deck[0] = c
			side.charge = u
			c.sp = u.sp
			u.sp = []
			side.revealed = c.uid
			_move(u, "charge", "deck", "charge")
			_move(c, "swap", "charge", "deck")
			_unit_note(u, c)
			lines.append("%s swaps places with %s." % [source, _title(c)])
		_: return false
	return true

func _charge(u, p):
	if u.failed or hushed[p] or u.silenced: return
	var t = _top(p)
	var v = _value(u, "v")
	var source = _title(u)
	if map_mode and _map_charge(u, p, t, v, source): return
	match _key(u):
		"Ambusher": _give(u, "arm", v, source, u.uid)
		"Namaki Fishmonger": _hit(t, v, u, source)
		"Scholar":
			for k in v: _train(t, source, u.uid)
		"Man-at-arms": _give(u, "sh", v, source, u.uid)
		"Sump Guardsman":
			if map_mode or (sides[1 - p].charge and _power(sides[1 - p].charge) > _power(u)): _give(u, "sh", v, source, u.uid)
		"Namaki Warleader":
			if t: _give(t, "arm", _power(u) - _power(t), source, u.uid)
		"Sand Sailor":
			if map_mode:
				_hit(_ahead(1 - p), v, u, source, false, true)

				u["rotate_back"] = not sides[p].deck.is_empty()
		"Recruiter":
			_unit_note(u, t)
			if t and not map_mode: t.dmg = 0
			for k in v:
				var recruit = _drifter(p)
				sides[p].deck.push_front(recruit)
				_move(recruit, "arrive", "new", "deck")
			sides[p].revealed = _top(p).uid
			lines.append("%s adds %d Drifters to the front." % [source, v])

# Map vs. Rival Charge abilities that differ from the Bazaar's. True when handled.
func _map_charge(u, p, t, v, source) -> bool:
	var enemy = sides[1 - p].charge
	match _key(u):
		"Sump Underdog":
			if enemy and _start_power(enemy) > _start_power(u): _give(u, "arm", v, source, u.uid)
		"Challenger":
			if enemy: _give(u, "arm", _start_power(enemy), source, u.uid)
		"Warden": _give(u, "sh", v, source, u.uid)
		"Dowser Oracle": _give(t, "sh", v, source, u.uid)
		"Dowser Evangelist": _give(t, "arm", _power(u), source, u.uid)
		"Dread-Mount":
			# Marked now, defeated at the casualty step like Lethal, so tokens the
			# enemy gains in this same step can't save it and seat order never matters.
			for target in [enemy, _top(1 - p)]:
				if target and _start_power(target) < _start_power(u) and not target.lethal:
					target.lethal = u.uid
					_unit_note(u, target)
		"Twin Drifters":
			for k in v:
				var twin = _drifter(p)
				sides[p].deck.push_front(twin)
				_move(twin, "arrive", "new", "deck")
				_give(twin, "arm", u.arm, source, u.uid)
			sides[p].revealed = _top(p).uid
			lines.append("%s adds a Drifter to the front." % source)
		"Sand Sailor":
			u["rotate_back"] = not sides[p].deck.is_empty()
			_unit_note(u, u)
		"Fencer": pass # resolved for both seats at once in _charges
		"Recruiter": pass # map Recruiter only works at Produce
		_: return false
	return true

func _start_power(u) -> int:
	return int(charge_powers.get(u.uid, _power(u)))

func _charges(pair):
	if map_mode:
		charge_powers = {}
		for p in 2:
			for u in [sides[p].charge, _top(p)]:
				if u: charge_powers[u.uid] = _power(u)
		_fencers(pair)
	for p in 2:
		var u = pair[p]
		if not u or hushed[p]: continue
		_charge(u, p)
		if map_mode and _has(u, "Dowser's Blessing") and _can_charge(u):
			_note("Dowser's Blessing", p, u, u)
			_charge(u, p)
		if map_mode and _has(u, "Katana") and sides[p].charge == u:
			_give(u, "arm", int(catalog["Katana"].lv[0]), "Katana", u.uid)
		if _has(u, "War Horn") and not u.failed and _top(p) and _can_reveal(_top(p)):
			_note("War Horn", p, u, _top(p))
			for k in int(catalog["War Horn"].lv[0]): _reveal(_top(p), p)
	charge_powers = {}

# Fencer (map): both seats' Fencers strip the enemy charging unit's Might and
# gear at the same moment, before other Charge abilities. Discarded gear leaves
# the match (reported in the result).
func _fencers(pair) -> void:
	var strips := []
	for p in 2:
		var u = pair[p]
		if u and not hushed[p] and not u.silenced and not u.failed and _key(u) == "Fencer" and sides[1 - p].charge:
			strips.append([u, sides[1 - p].charge])
	for strip in strips:
		var target = strip[1]
		if not target.arm and _gear_list(target).is_empty(): continue
		_unit_note(strip[0], target)
		target.arm = 0
		for g in _gear_list(target): sides[target.owner].discarded.append(g)
		target.gear = ""
		target.extra = []
		lines.append("%s discards %s’s Might and gear." % [_title(strip[0]), _title(target)])

func _waiting(p):
	return _top(p).sp if _top(p) else sides[p].tail

func _spell(layer):
	for p in 2:
		if not layer[p]: continue
		_note(layer[p],p)
		lines.append("%s’s %s surfaces." % [sides[p].label,layer[p]])
		if sides[p].silence:
			sides[p].silence -= 1
			layer[p] = ""
			lines.append("Silence cancels the miracle.")
	var caught = [false,false]
	for p in 2:
		if layer[p] and catalog[layer[p]].bat=="silence":
			if layer[1-p]:
				caught[1-p] = true
				lines.append("Silence cancels %s." % layer[1-p])
			else:
				sides[1-p].silence += int(catalog[layer[p]].get("bn",1))
				lines.append("%s’s next Reveal is silenced." % sides[1-p].label)
	for effect in ["shield","wind","sabotage","ambush"]:
		for p in 2:
			var n = layer[p]
			if not n or caught[p] or catalog[n].bat!=effect: continue
			var v = int(catalog[n].get("bn",1))
			var own = _ahead(p)
			var enemy = _ahead(1-p)
			match effect:
				"shield": _give(own,"sh",v,n)
				"wind":
					if own:
						_note(n,p,null,own)
						own.wind += 1
						lines.append("Second Wind attaches to %s." % _title(own))
				"sabotage":
					if enemy:
						_note(n,p,null,enemy)
						lines.append("Sabotage strips %s of Might and Shields." % _title(enemy))
						enemy.arm = 0
						enemy.sh = 0
				"ambush": _hit(enemy,v,null,n)

func _surface(chargers=[]):
	while _waiting(0) or _waiting(1):
		var layer = []
		for p in 2:
			var queue = _waiting(p)
			layer.append(queue.pop_front() if queue else "")
		if chargers:
			_charges(chargers)
			chargers = []
		_spell(layer)
		_flush()

func _advance():
	var chargers = [null, null]
	for p in 2:
		var side = sides[p]
		if not side.charge and side.deck:
			side.charge = side.deck.pop_front()
			_move(side.charge, "charge", "deck", "charge")
			chargers[p] = side.charge
			lines.append("%s charges." % _title(side.charge))
	var incoming = [_revealed(0), _revealed(1)]
	var has_spells = not _waiting(0).is_empty() or not _waiting(1).is_empty()
	var reveals = [] if has_spells else _mark_reveals()
	_frame("Charge")
	_hush(incoming)
	if has_spells:
		_surface(chargers)
		_frame("Charge abilities & battle miracles")
		reveals = _mark_reveals()
	else:
		_charges(chargers)
		_flush()
	_reveal_round(reveals)
	if map_mode:
		for p in 2:
			var charging = sides[p].charge
			if charging and charging.get("rotate_back", false):
				charging.rotate_back = false
				sides[p].deck.append(charging)
				sides[p].charge = null
				_move(charging, "back", "charge", "deck_bottom")
				_unit_note(charging, charging)
	hushed = [false, false]
	_frame("Reveal abilities" if has_spells else "Charge & Reveal abilities")

func _fight():
	var pair = [sides[0].charge,sides[1].charge]
	for p in 2:
		if not map_mode and _key(pair[p])=="Fencer" and pair[1-p].arm:
			_unit_note(pair[p],pair[1-p])
			pair[1-p].arm = 0
			lines.append("%s removes the opposing charger’s Might." % _title(pair[p]))
	_frame("Before the fight")
	for p in 2:
		var u = pair[p]
		var target = pair[1-p]
		var amount = _power(u)
		if not map_mode and _ability(u)=="Sump Underdog" and _power(target)>amount: amount += _value(u,"v")
		if _ability(u)=="Assassin" and _top(1-p): target = _top(1-p)
		var spill = null
		if _ability(u)=="Mounted Lancer" or _has(u,"Lance"):
			spill = _at(sides[1-p].deck,0 if target==pair[1-p] else 1)
		_hit(target,amount,u,_title(u),true,_has(u,"Battle Axe") or (map_mode and _ability(u)=="Shieldbreaker"),spill)
		var t = _top(p)
		if not map_mode and t and _ability(t)=="Marksman": _hit(_back(1-p),_power(t),t,_title(t),true)
	_flush()
	if map_mode:
		# Marksman attacks after its charging unit does, as its own hit.
		for p in 2:
			var t = _top(p)
			if t and _ability(t)=="Marksman": _hit(_back(1-p),_power(t),t,_title(t),true)
		_flush()
		for p in 2:
			if _ability(pair[p])=="Tactician" and sides[p].deck.size() > 1:
				var moved = sides[p].deck.pop_front()
				sides[p].deck.append(moved)
				_move(moved, "back", "deck", "deck_bottom", 0)
				_unit_note(pair[p], moved)
				lines.append("%s sends %s to the back." % [_title(pair[p]), _title(moved)])
	for p in 2:
		var t = _top(p)
		if not map_mode and t and _key(t)=="Novice Soldier": _give(t,"arm",_value(t,"v"),_title(t),t.uid)
		if not map_mode and _key(pair[p])=="Veteran Soldier": _give(t,"arm",_value(pair[p],"x"),_title(pair[p]),pair[p].uid)
	_frame("Fight")

func _in_play(p):
	var cards = sides[p].deck.duplicate()
	if sides[p].charge: cards.push_front(sides[p].charge)
	return cards

func _dead(u):
	return u and u.dmg>=_power(u)

func _save(u,source):
	var side = sides[u.owner]
	var from_charge: bool = side.charge==u
	_move(u,"save","charge" if from_charge else "deck","deck_bottom",0 if from_charge else side.deck.find(u))
	if side.charge == u: side.charge = null
	else:
		var index = side.deck.find(u)
		side.deck.remove_at(index)
		var next = _at(side.deck,index)
		if next: next.sp = u.sp+next.sp
		else: side.tail = u.sp+side.tail
		u.sp = []
	side.deck.append(u)
	u.sp = side.tail+u.sp
	side.tail = []
	u.dmg = 0
	u.wind = 0
	lines.append("%s saves %s and sends it to the back." % [source,_title(u)])

func _casualties():
	for h in spills:
		if _in_play(h.u.owner).has(h.u): _damage(h)
	spills = []
	_frame("Overrun")
	for p in 2:
		for u in _in_play(p):
			if u.lethal and not _dead(u):
				var source = units_by_id[u.lethal]
				if _key(source) in ["Executioner", "Dread-Mount"]: _unit_note(source,u)
				else: _note("Poison Oil",source.owner,source,u)
				u.dmg = _power(u)
				lines.append("Lethal defeats %s." % _title(u))
			u.lethal = false
	_frame("Lethal")
	for p in 2:
		for u in _in_play(p):
			if not _dead(u) and (u.brawl or u.balm):
				if u.brawl: _unit_note(u,u)
				else: _note("Healing Balm",p,u,u)
				u.dmg = 0 if u.brawl else maxi(0,u.dmg-u.balm)
				lines.append("%s heals after surviving an attack." % _title(u))
			u.brawl = false
			u.balm = 0
	_frame("Survival heals")
	for guard in 200:
		for p in 2:
			var c = sides[p].charge
			var t = _top(p)
			if _dead(c) and t and _ability(t)=="Field Medic" and t.saves<_value(t,"v"):
				t.saves += 1
				_unit_note(t,c)
				_save(c,_title(t))
		for p in 2:
			if sides[p].infirmary:
				for u in _in_play(p):
					if _dead(u):
						_note("Infirmary Tent",p,null,u)
						_save(u,"Infirmary Tent")
						sides[p].infirmary = false
						break
		for p in 2:
			for u in _in_play(p):
				if _dead(u) and u.wind:
					_note("Second Wind",p,null,u)
					_save(u,"Second Wind")
		var dying = []
		for p in 2:
			for u in _in_play(p):
				if _dead(u): dying.append(u)
		if dying:
			_defeats(dying)
			continue
		_frame("Saves")
		var surfaced = not _waiting(0).is_empty() or not _waiting(1).is_empty()
		if surfaced:
			_surface()
			_frame("Battle miracles")
		var pair = _mark_reveals()
		if pair[0] or pair[1]:
			_hush(pair)
			_reveal_round(pair)
			hushed = [false,false]
			_frame("Reveal abilities")
		elif not surfaced: break

func _replacements(u):
	var result = []
	if _ability(u)=="Spineless Recruit":
		for k in _value(u,"v"): result.append(_drifter(u.owner))
	if result:
		var first = result[0]
		_unit_note(u,first)
		# Map: the Drifter keeps only the gear (the card says nothing of tokens).
		if not map_mode:
			first.arm = u.arm
			first.sh = u.sh
		first.tr = maxi(first.tr,u.tr)
		first.gear = u.gear
		first.extra = u.extra
		u.gear = ""
		u.extra = []
		first.wind = u.wind
		lines.append("%s is replaced by %d Drifter(s)." % [_title(u),result.size()])
	return result

func _defeats(dying):
	var behind = {}
	var buffs = []
	for p in 2:
		var t = _top(p)
		if t and not dying.has(t):
			var bonus = 0
			if _ability(t)=="Corpse Looter":
				for dead in dying: bonus += dead.arm
			elif _ability(t)=="Night Watchman" and dying.has(sides[p].charge):
				bonus = _value(t,"v")
			if bonus: buffs.append([t,bonus])
	for u in dying:
		var killer = units_by_id.get(u.last_hit)
		if map_mode and killer and killer.owner != u.owner and _ability(killer) == "Sellsword":
			bounty[killer.owner] += _value(killer, "v")
			_unit_note(killer, u)
			lines.append("%s earns %d water." % [_title(killer), _value(killer, "v")])
	for u in dying:
		var side = sides[u.owner]
		var after = side.deck if side.charge==u else side.deck.slice(side.deck.find(u)+1)
		behind[u.uid] = after.filter(func(x):return not dying.has(x))
		var from_charge: bool = side.charge==u
		_move(u,"defeat","charge" if from_charge else "deck","grave",0 if from_charge else side.deck.find(u))
		lines.append("%s is defeated." % _title(u))
	for side in sides:
		var deck = []
		if side.charge and dying.has(side.charge):
			var replacements = _replacements(side.charge)
			side.charge = replacements.pop_front()
			if side.charge: _move(side.charge,"arrive","new","charge")
			for replacement in replacements: _move(replacement,"arrive","new","deck")
			deck.append_array(replacements)
		var carry = []
		for u in side.deck:
			if dying.has(u):
				carry.append_array(u.sp)
				u.sp = []
				var rs = _replacements(u)
				if rs:
					rs[0].sp = carry
					carry = []
					for replacement in rs: _move(replacement,"arrive","new","deck",deck.size())
					deck.append_array(rs)
			else:
				u.sp = carry+u.sp
				carry = []
				deck.append(u)
		side.deck = deck
		side.tail = carry+side.tail
	for u in dying:
		u.dmg = 0
		sides[u.owner].grave.append(u)
	_frame("Casualties")
	for buff in buffs: _give(buff[0],"arm",buff[1],_title(buff[0]),buff[0].uid)
	for u in dying:
		if _has(u,"Heirloom Blade"):
			for t in behind[u.uid]:
				if not t.gear and sides[u.owner].deck.has(t):
					_note("Heirloom Blade",u.owner,u,t)
					t.gear = "Heirloom Blade"
					if u.gear == "Heirloom Blade": u.gear = ""
					else: u.extra.erase("Heirloom Blade")
					lines.append("Heirloom Blade passes to %s." % _title(t))
					break
	_frame("When-defeated abilities")
	for u in dying:
		match _key(u):
			"Desperate Infantry": _hit(_ahead(1-u.owner),_value(u,"v"),null,_title(u),false,false,null,u.uid)
			"Veteran Knight": _give(_at(behind[u.uid],0),"arm",_value(u,"v"),_title(u),u.uid)
	_flush()
	_frame("On My Death abilities")
