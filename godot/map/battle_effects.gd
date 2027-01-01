extends "res://battle_rules.gd"

# Map changes trigger timing and equipment. Movement, damage ordering, saves,
# simultaneous defeats and playback frames stay in the common battle resolver.
const Gear = preload("res://map/equipment.gd")
var water := [0, 0]
var losses := [0, 0]
var lost_equipment := {}
var defeated_gear := {}

func _unit(entry, p):
	var u = super._unit(entry, p)
	u.extra_gear = entry.get("extra_gear", []).duplicate()
	if "Zweihander" in Gear.items(u):
		u.arm = 0
		u.sh = 0
	return u

func _map_unit(u) -> Dictionary:
	return {"map_id":u.map_id, "gear":u.gear, "extra_gear":u.extra_gear}

# The playback uid follows a card through combat. map_id reconnects it to
# its original field or recovery slot, even with duplicate unit names.
func _snap(u):
	var snapshot = super._snap(u)
	if snapshot:
		snapshot.map_id = u.map_id
		snapshot.extra_gear = u.extra_gear.duplicate()
	return snapshot

func _key(u):
	return "Silenced" if u.get("silenced", false) else super._key(u)

func _power(u):
	var title: String = u.name if u.get("silenced", false) else _key(u)
	return int(catalog[title].p[0]) + u.arm + Gear.bonus(u, catalog)

func _give(u, kind, count, source, from_uid = -1):
	if u and "Zweihander" in u.extra_gear: return
	super._give(u, kind, count, source, from_uid)

func _hush(pair):
	# Both interceptors in the same Reveal window get their trigger.
	var silencing := []
	for u in pair:
		if u and _key(u) == "Namaki Interceptor": silencing.append(u)
	for u in silencing:
		for target in [sides[1-u.owner].charge, _top(1-u.owner)]:
			if target:
				target.silenced = true
				_unit_note(u, target)
				if capture_frames: lines.append("%s silences %s." % [_title(u), _title(target)])

func _reveal_round(pair):
	if sides[0].grave.is_empty() and sides[1].grave.is_empty() and not sides[0].charge and not sides[1].charge:
		_hush(pair)
	for p in 2:
		var u = pair[p]
		if not u or u not in sides[p].deck or u.get("silenced", false): continue
		var times := 1 + Gear.items(u).count("Dowser's Blessing")
		if sides[p].charge: times += Gear.items(sides[p].charge).count("War Horn")
		for i in times: _reveal(u, p)
	_flush()

func _charges(pair):
	# A charger may face an incumbent who isn't in this trigger pair.
	# Read both powers before either Charge or its repetitions can grant Might.
	var opposing_power := [0, 0]
	for p in 2:
		if pair[p] and _key(pair[p]) == "Challenger" and sides[1-p].charge:
			opposing_power[p] = _power(sides[1-p].charge)
	for p in 2:
		var u = pair[p]
		if not u or u.get("silenced", false): continue
		var times := 1 + Gear.items(u).count("Dowser's Blessing")
		if _top(p): times += Gear.items(_top(p)).count("War Drums")
		for i in times: _map_charge(u, p, opposing_power[p])

func _reveal(u, p):
	var front = sides[p].charge
	var enemy = 1 - p
	var n: String = _title(u)
	if u.get("silenced", false): return
	if u.name == "Foolish Wanderer" and not u.copy and front:
		u.copy = _key(front)
		if u.copy == "Silenced": u.copy = front.name; u.silenced = true; return
		_unit_note(u, front)
	match _key(u):
		"Dowser Initiate": _give(front, "arm", _power(u), n, u.uid)
		"Arsonist":
			_hit(sides[enemy].charge, _power(u), u, n)
			_hit(_top(enemy), _power(u), u, n)
		"Namaki Spearfisher": _hit(_ahead(enemy), _power(u), u, n, false, true)
		"Novice Soldier":
			if front: _give(u, "arm", _power(front) - _power(u), n, u.uid)
		"Outrider Drifter":
			if front and front != u and _top(p) == u:
				sides[p].deck[0] = front
				sides[p].charge = u
				sides[p].revealed = front.uid
				_move(front, "back", "charge", "deck")
				_move(u, "charge", "deck", "charge")
		"Sand Sailor": _hit(_ahead(enemy), 3, u, n)
		_: super._reveal(u, p)
	for item in Gear.items(u):
		if item == "War Banner": _give(front, "arm", 2, item, u.uid)
		if item == "Buckler": _give(u, "sh", 1, item, u.uid)

func _map_charge(u, p, opposing_power: int):
	var other = _top(p)
	var n: String = _title(u)
	match _key(u):
		"Recruiter", "Sand Sailor": pass
		"Dowser Oracle": _give(other, "sh", 1, n, u.uid)
		"Dowser Evangelist": _give(other, "arm", _power(u), n, u.uid)
		"Skeleton": _give(u, "arm", losses[p], n, u.uid)
		"Challenger": _give(u, "arm", opposing_power, n, u.uid)
		"Warden": _give(u, "sh", 2, n, u.uid)
		"Twin Drifters":
			var token = _drifter(p)
			token.arm = u.arm
			sides[p].deck.push_front(token)
			_move(token, "arrive", "new", "deck")
		_: super._charge(u, p)
	_give(u, "arm", 2 * Gear.items(u).count("Katana"), "Katana", u.uid)

func _damage(h):
	var u = h.u
	var actor = h.source
	if actor and "Battle Axe" in Gear.items(actor): h.brk = true
	var previous = u.dmg
	var amount = super._damage(h)
	if amount > 0:
		# Power is stable only within this hit. Recompute after the next effect.
		var power = _power(u)
		var died = u.dmg >= power
		if actor and not died and "Poison Oil" in Gear.items(actor): u.lethal = actor.uid
		if actor and died and previous < power: u.killer = actor.uid
		if h.attack and not died:
			u.brawl = false
			u.balm = 2 * (int(_key(u) == "Brawler") + Gear.items(u).count("Healing Balm"))
	return amount

func _fight():
	var pair := [sides[0].charge, sides[1].charge]
	var powers := [_power(pair[0]), _power(pair[1])]
	# Lock in conditional effects before either side strips gear or moves a unit.
	var gains := []
	var defeats := []
	for p in 2:
		var u = pair[p]
		match _key(u):
			"Sump Underdog":
				if powers[1-p] > powers[p]: gains.append(u)
			"Dread-Mount":
				if powers[1-p] < powers[p]: defeats.append([u, pair[1-p]])
				var next = _top(1-p)
				if next and _power(next) < powers[p]: defeats.append([u, next])
	for p in 2:
		var u = pair[p]
		var target = pair[1-p]
		match _key(u):
			"Fencer":
				target.arm = 0
				if not Gear.items(target).is_empty():
					lost_equipment[target.map_id] = Gear.items(target)
					Gear.assign(target, [])
				_unit_note(u, target)
			"Shieldbreaker": target.sh = 0
			"Tactician":
				if sides[p].deck.size() > 1:
					var next = sides[p].deck.pop_front()
					sides[p].deck.append(next)
					_move(next, "back", "deck", "deck_bottom")
			"Sand Sailor":
				if sides[p].deck.any(func(member): return _key(member) != "Sand Sailor"):
					sides[p].deck.append(u)
					sides[p].charge = null
					_move(u, "back", "charge", "deck_bottom")
	# Discard existing Might first. A locked-in defeat still applies after gains.
	for u in gains: _give(u, "arm", 2, _title(u), u.uid)
	for defeat in defeats:
		defeat[1].dmg = _power(defeat[1])
		_unit_note(defeat[0], defeat[1])
	_frame("Before the fight")
	if not sides[0].charge or not sides[1].charge or _dead(pair[0]) or _dead(pair[1]): return
	for p in 2:
		var u = pair[p]
		var target = _back(1-p) if _key(u) == "Assassin" else pair[1-p]
		var spill = _top(1-p) if target == pair[1-p] and (_key(u) == "Mounted Lancer" or "Lance" in Gear.items(u)) else null
		_hit(target, _power(u), u, _title(u), true, "Battle Axe" in Gear.items(u), spill)
		var other = _top(p)
		if other and _key(other) == "Marksman": _hit(_back(1-p), _power(other), other, _title(other), true)
	_flush()
	_frame("Fight")

func _defeats(dying):
	for unit in dying:
		losses[unit.owner] += 1
		var killer = units_by_id.get(unit.get("killer", -1))
		if killer and killer.owner != unit.owner and _key(killer) == "Sellsword":
			water[killer.owner] += 1
		if "Heirloom Blade" in Gear.items(unit) and _key(unit) != "Spineless Recruit":
			var behind = sides[unit.owner].deck
			if sides[unit.owner].charge != unit: behind = behind.slice(behind.find(unit) + 1)
			for item in Gear.items(unit):
				if item != "Heirloom Blade": continue
				for ally in behind:
					if ally in dying or Gear.items(ally).size() >= Gear.capacity(ally): continue
					var carried := Gear.items(unit)
					carried.erase(item)
					Gear.assign(unit, carried)
					Gear.assign(ally, Gear.items(ally) + [item])
					_note(item, unit.owner, unit, ally)
					break
	super._defeats(dying)
	for unit in dying:
		if unit.map_id >= 0: defeated_gear[unit.map_id] = Gear.items(unit)
