extends RefCounted
## A bounded set of simultaneous formation actions. Only the viewer's own
## committed cards and inventory are needed. The caller supplies sampled
## inventories when building the other side's hypothetical answers.
const Gear = preload("res://map/equipment.gd")
const Rules = preload("res://map_rules.gd")
const Policy = preload("res://map/ai_policy.gd")

static func _add(options: Array, deck: Array) -> void:
	var action := ["formation", deck]
	if action not in options: options.append(action)

static func _allocate(order: Array, pool: Array, start: int, arm: int, sh: int, split: bool) -> Array:
	var deck := []
	var eligible := []
	var slot := 0
	for i in order.size():
		var unit: Dictionary = order[i]
		var entry := {"name":unit.name,"map_id":unit.map_id,"arm":0,"sh":0}
		deck.append(entry)
	# All gear can be detached in the editor, including previously worn gear.
	# Deal each physical copy at most once, respecting the Swordsman's slots.
	for i in deck.size():
		var index := (start + i) % deck.size()
		var entry: Dictionary = deck[index]
		var items := pool.slice(slot, slot + Gear.capacity(entry))
		slot += items.size()
		if not items.is_empty(): Gear.assign(entry, items)
		if "Zweihander" not in items: eligible.append(index)
	if eligible.is_empty(): return deck
	if split:
		for i in arm: deck[eligible[i % eligible.size()]].arm += 1
		for i in sh: deck[eligible[(1+i) % eligible.size()]].sh += 1
	else:
		deck[eligible.front()].arm = arm
		deck[eligible.front()].sh = sh
	return deck

# A projected purchase can displace an equipped item. Keep the current
# lineup as an explicit option and try a rotation only when slots compete.
# Reuse the legal allocation path without building the full formation menu.
static func projected(r: Rules, seat: int, policy: Policy, base: Array) -> Array:
	var player: Dictionary = r.state.players[seat]
	if player.gear.is_empty() or base.is_empty(): return base
	var slots := 0
	var pool: Array = player.gear.duplicate()
	for unit in r.state.battle.armies[seat]:
		slots += Gear.capacity(unit)
		pool.append_array(Gear.items(unit))
	if pool.size() <= slots: return base
	var pick := policy.rollout_index(seat,pool.size()+1)
	if pick <= 0: return base
	var start := pick - 1
	var bonus := r.battle_bonuses(seat)
	return _allocate(base,pool.slice(start) + pool.slice(0,start),0,
		player.arm + bonus.arm,player.sh + bonus.sh,false)

static func choices(r: Rules, seat: int, policy: Policy) -> Array:
	var base := policy.formation(r,seat)
	var options := []
	_add(options,base)
	# Try every single transposition, including changing only a rear support.
	for i in base.size():
		for j in range(i+1,base.size()):
			var order := base.duplicate()
			order[i] = base[j]
			order[j] = base[i]
			_add(options,order)
	var reverse := base.duplicate()
	reverse.reverse()
	_add(options,reverse)
	var player: Dictionary = r.state.players[seat]
	var bonus := r.battle_bonuses(seat)
	var arm: int = player.arm + bonus.arm
	var sh: int = player.sh + bonus.sh
	var gear: Array = player.gear.duplicate()
	for unit in r.state.battle.armies[seat]: gear.append_array(Gear.items(unit))
	if gear.is_empty() and arm + sh == 0: return options
	# Spending no permanent tokens and holding gear in reserve are legal too.
	_add(options,_allocate(base,[],0,bonus.arm,bonus.sh,false))
	_add(options,_allocate(base,gear,0,bonus.arm,bonus.sh,false))
	_add(options,_allocate(base,[],0,arm,sh,false))
	for i in base.size():
		_add(options,_allocate(base,gear,i,arm,sh,false))
		_add(options,_allocate(base,gear,i,arm,sh,true))
		_add(options,_allocate(reverse,gear,i,arm,sh,false))
	# Compare alternative gear even if there is only one fighter.
	for i in range(1,gear.size()):
		if gear[i] in gear.slice(0,i): continue
		var pool := gear.slice(i) + gear.slice(0,i)
		_add(options,_allocate(base,pool,0,arm,sh,false))
	return options
