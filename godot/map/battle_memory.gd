extends RefCounted
## Public observations only. A group is a bag of revealed faces among a set
## of indistinguishable backs. Neither persistent unit IDs nor stack order
## are evidence for matching a face to a back.
const Gear = preload("res://map/equipment.gd")
const RECOVERY := -1

static func _occupied(player: Dictionary, place: int, token: bool) -> bool:
	if place == RECOVERY: return not token and not player.recover.is_empty()
	for unit in player.units:
		if unit.at == place and (unit.name == "Drifter") == token: return true
	return false

static func _merge(groups: Array, places: Array, token := false) -> Dictionary:
	var bag := {"places":places.duplicate(), "faces":[]}
	if token: bag.token = true
	for i in range(groups.size()-1,-1,-1):
		var old: Dictionary = groups[i]
		if old.get("token",false) != token: continue
		if not old.places.any(func(at): return at in places): continue
		for place in old.places:
			if place not in bag.places: bag.places.append(place)
		bag.faces.append_array(old.faces)
		groups.remove_at(i)
	return bag

static func _retain(state, seat: int, bag: Dictionary) -> void:
	if bag.faces.is_empty(): return
	bag.places = bag.places.filter(func(at): return _occupied(state.players[seat], at, bag.get("token",false)))
	if not bag.places.is_empty(): state.sightings[seat].append(bag)

# A visible move of a lone card is exact. After a split, either pile
# could contain a previously seen card. Never consult which ID moved.
static func move(state, seat: int, places: Array, token := false) -> void:
	if state.sightings[seat].is_empty(): return
	_retain(state, seat, _merge(state.sightings[seat], places, token))

# A face-down sale or discard may have removed any card in that pile.
static func forget(state, seat: int, places: Array, token := false) -> void:
	if not state.sightings[seat].is_empty(): _merge(state.sightings[seat], places, token)

# Token backs are distinct. After reassignment we cannot tell which old
# attachment belonged to a fighter in a mixed pile. Replace that evidence
# with only the equipped survivors made public by this battle.
static func reveal_tokens(state, seat: int, origins: Array, survivors: Array) -> void:
	if not origins.is_empty(): forget(state, seat, origins, true)
	for unit in survivors:
		var items := Gear.items(unit)
		if items.is_empty(): continue
		var group := _merge(state.sightings[seat],[unit.at],true)
		group.faces.append({"name":"Drifter","items":items})
		_retain(state,seat,group)

# Called on resolution only, after both formations became visible. Pair
# the public casualty/survivor destination with its face for this event.
static func reveal(state, seat: int, origins: Array) -> void:
	var groups: Array = state.sightings[seat]
	var past := _merge(groups, origins)
	var player: Dictionary = state.players[seat]
	var arrivals := {}
	for unit in state.battle.armies[seat]:
		if unit.id < 0 or unit.name == "Drifter": continue
		var prior: int = past.faces.find_custom(func(face): return face.name == unit.name)
		if prior >= 0: past.faces.remove_at(prior)
		var place: int = RECOVERY if unit in player.recover else unit.at
		if not arrivals.has(place): arrivals[place] = []
		arrivals[place].append({"name":unit.name,"items":Gear.items(unit)})
	_retain(state,seat,past)
	for place in arrivals:
		var group := _merge(groups,[place])
		group.faces.append_array(arrivals[place])
		_retain(state,seat,group)

# Assign revealed faces before shuffling the remaining deck. Slot keys
# belong only to this one sample. They never persist into a later sample.
static func deal(player: Dictionary, groups: Array, rng: RandomNumberGenerator) -> Dictionary:
	var assigned := {}
	for group in groups:
		var slots := []
		for zone in ["units","recover"]:
			for unit in player[zone]:
				var place: int = RECOVERY if zone == "recover" else unit.at
				if place in group.places and (unit.name == "Drifter") == group.get("token",false): slots.append(unit.id)
		if slots.size() < group.faces.size(): continue
		for face in group.faces:
			var key = slots.pop_at(rng.randi_range(0,slots.size()-1))
			assigned[key] = face
	return assigned
