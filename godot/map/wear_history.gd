extends RefCounted

# Presentation-only ledger. Never advances the rules RNG. One reader for both
# live Map playback and the standalone comparison viewer.
const Gear = preload("res://map/equipment.gd")
var _seen := {}
var _profiles := {}
var _gear_slots := {}
var _changes := {}
var _rng := RandomNumberGenerator.new()
var _cfg := {}
const SUMMON := -10000

# Several temporary Drifters can share a negative map sentinel. Their playback
# UIDs are unique inside this encounter, until the board assigns retained IDs.
static func card_id(unit: Dictionary) -> int:
	return unit.map_id if unit.map_id >= 0 else SUMMON-int(unit.uid)

func adopt_summons(side: Dictionary, spawned: Array) -> void:
	var index := 0
	# The resolver returns surviving charge first, then the remaining deck.
	for unit in [side.charge] + side.deck:
		if index >= spawned.size(): return
		if not unit or unit.map_id >= 0: continue
		var old := card_id(unit)
		var id: int = spawned[index].id
		index += 1
		if _profiles.has(old): _profiles[id] = _profiles[old]
		var titles := Gear.items(unit)
		for i in titles.size():
			var copy := titles.slice(0,i).count(titles[i])
			var source := _gear_key(old,titles[i],copy)
			var dest := _gear_key(id,titles[i],copy)
			if _profiles.has(source): _profiles[dest] = _profiles[source]
			_gear_slots[dest] = gear_slot(old,titles[i],copy)

func profile(id: int, frame := -1) -> Dictionary:
	return _at(id,frame)

func gear_profile(id: int, title: String, copy := 0, frame := -1) -> Dictionary:
	return _at(_gear_key(id,title,copy),frame)

func _gear_key(id: int, title: String, copy: int) -> String:
	return "%d/%s/%d" % [id,title,copy]

# The rules store gear as titles. Formation keeps the actual dragged sheets
# alive, so each sheet can carry its own wear through swaps and duplicate gear.
# Owner zero is the local bench. Board unit IDs begin at one.
func gear_slot(id: int, title: String, copy: int) -> int:
	return _gear_slots.get(_gear_key(id,title,copy),id*8+copy)

func commit_gear(sheets: Array) -> void:
	for sheet in sheets:
		if not sheet.has("wear_origin"): continue
		_profiles.erase(sheet.wear_origin)
		_gear_slots.erase(sheet.wear_origin)
	for sheet in sheets:
		if not sheet.has("wear_origin"): continue
		var key := _gear_key(sheet.wear_owner,sheet.title,sheet.wear_copy)
		if not sheet.wear_marks.is_empty(): _profiles[key] = sheet.wear_marks
		_gear_slots[key] = sheet.wear_slot

func bind_gear(sheet: Dictionary, id: int, copy: int) -> void:
	if not sheet.has("wear_origin"):
		sheet.wear_origin = _gear_key(id,sheet.title,copy)
		sheet.wear_slot = gear_slot(id,sheet.title,copy)
		sheet.wear_marks = gear_profile(id,sheet.title,copy)
	sheet.wear_owner = id
	sheet.wear_copy = copy

# Frame-local versions let a replay scrub back past a hit without rerolling it.
func _at(key, frame: int) -> Dictionary:
	if frame >= 0:
		var changes: Array = _changes.get(key,[])
		for i in range(changes.size()-1,-1,-1):
			if changes[i][0] <= frame: return changes[i][1]
	return _profiles.get(key,{})

func _edit(key, frame: int) -> Dictionary:
	if not _changes.has(key):
		_changes[key] = [[-1,_profiles.get(key,{})]]
	var changed: Array = _changes[key]
	if changed.back()[0] != frame:
		var p: Dictionary = changed.back()[1].duplicate(true)
		if p.is_empty():
			p = {"battles":0,"abrasion":0.0,"burnish":0.0,"scratches":[],"depths":[],"visibility":[],
				"chips":[],"corners":Vector4.ZERO,"seed":_rng.randi() & 65535}
		changed.append([frame,p])
		_profiles[key] = p
	return changed.back()[1]

func _roll(percent: float) -> bool:
	return percent >= 100. or (percent > 0. and _rng.randf() < percent * .01)

func _scratch(p: Dictionary, strength: float, field := false) -> void:
	var center := Vector2(_rng.randf(),_rng.randf())
	var angle := _rng.randf_range(-PI,PI)
	if _roll(65.):
		center = center.lerp(Vector2(.5,.5),_rng.randf_range(.1,.65))
		if field: angle = PI*.5 + _rng.randfn(0.,.43)
	var length := _rng.randf_range(.085,.27 + .15 * strength)
	p.scratches.append(Vector4(center.x,center.y,angle,length))
	p.depths.append(_rng.randf_range(.12,.58+.42*strength))
	var chance := _rng.randf() * 100.
	var clear := float(_cfg.get("wear_clear",3.))
	p.visibility.append(1. if chance < clear else (.25 if chance < clear + float(_cfg.get("wear_faint",22.)) else 0.))

func _rub(p: Dictionary, amount: float) -> void:
	var v := clampf(amount*float(_cfg.get("wear_abrasion",1.)),0.,1.)
	p.abrasion += (1.-p.abrasion)*v
	if _roll(_cfg.get("wear_burnish",20.)): p.burnish += (1.-p.burnish)*v

func _participate(key, frame: int, participants: Dictionary) -> void:
	if participants.has(key): return
	participants[key] = true
	var p := _edit(key,frame)
	p.battles += 1
	_rub(p,_rng.randf_range(.045,.105))
	if _roll(_cfg.get("wear_participate",7.)): _scratch(p,0.)

func _edge() -> int:
	var weights := PackedFloat32Array([_cfg.get("wear_top",75.),_cfg.get("wear_right",10.),
		_cfg.get("wear_bottom",5.),_cfg.get("wear_left",10.)])
	return maxi(0,_rng.rand_weighted(weights)) if weights[0]+weights[1]+weights[2]+weights[3] > 0 else 0

func _chip(p: Dictionary, edge: int, force: float) -> void:
	var mm := lerpf(_cfg.get("wear_radius_min",2.),_cfg.get("wear_radius_max",8.),force)
	var span := mm / (63. if edge%2 == 0 else 88.)
	var at := _rng.randf()
	var a: Vector2 = [Vector2.ZERO,Vector2.RIGHT,Vector2.ONE,Vector2.DOWN][edge]
	var b: Vector2 = [Vector2.RIGHT,Vector2.ONE,Vector2.DOWN,Vector2.ZERO][edge]
	var center := a.lerp(b,at)
	var adjacent := []
	for i in p.chips.size():
		var chip: Vector4 = p.chips[i]
		var d := center.distance_to(Vector2(chip.x,chip.y))
		if d <= span: adjacent.append(Vector2(d+_rng.randf()*span*.42,i))
	adjacent.sort()
	var new_weight := float(_cfg.get("wear_new",35.))
	var grow_weight := float(_cfg.get("wear_grow",40.))
	var both_weight := float(_cfg.get("wear_both",25.))*(1.+force)
	var choice := _rng.randf()*(new_weight+grow_weight+both_weight)
	var size := _rng.randf_range(.003,.005+.052*force*force)
	if adjacent and choice >= new_weight:
		for j in _rng.randi_range(1,mini(adjacent.size(),1+int(3.*force))):
			var index := int(adjacent[j].y)
			var chip: Vector4 = p.chips[index]
			chip.z = minf(.057,chip.z+size*.35)
			chip.w = minf(1.,chip.w+.12+force*.17)
			p.chips[index] = chip
		if choice < new_weight+grow_weight: return
	for j in _rng.randi_range(1,1+int(force*3.)):
		var t := clampf(at+clampf(_rng.randfn(0.,.34),-1.,1.)*span,0.,1.)
		var pos := a.lerp(b,t)
		p.chips.append(Vector4(pos.x,pos.y,size if j==0 else size*.4,_rng.randf_range(.2,.55+.45*force)))

func _impact(p: Dictionary, ratio: float) -> void:
	var force := clampf(ratio*.25,0.,1.)
	if _roll(_cfg.get("wear_hit",10.)*ratio): _scratch(p,force)
	var edge := _edge()
	if _roll(_cfg.get("wear_edge",25.)*ratio): _chip(p,edge,force)
	var chance := float(_cfg.get("wear_bend",5.))*clampf(ratio-1.,0.,1.) + float(_cfg.get("wear_bend_step",10.))*maxf(0.,ratio-2.)
	if _roll(chance):
		var tip := (edge+_rng.randi_range(0,1))%4
		var corners: Vector4 = p.corners
		corners[tip] = minf(1.,corners[tip]+_rng.randf_range(.16,.27+force*.73))
		p.corners = corners

func record(battle_id: String, frames: Array, field_id: int, cfg: Dictionary) -> void:
	if _seen.has(battle_id): return
	_seen[battle_id] = true
	_changes.clear()
	for key in _profiles.keys():
		if key is String:
			if key.contains("/sh/") or key.get_slice("/",0).to_int() <= SUMMON: _profiles.erase(key)
		elif key <= SUMMON: _profiles.erase(key)
	_cfg = cfg
	_rng.seed = battle_id.hash()
	var participants := {}
	for index in frames.size():
		var frame: Dictionary = frames[index]
		var clash: bool = frame.kind == "Fight"
		var units := {}
		var involved := {}
		var spent := {}
		for side in frame.snap:
			for unit in side.deck + side.grave + [side.charge]:
				if unit: units[unit.uid] = unit
			if clash and side.charge: involved[side.charge.uid] = true
		var force := 0.
		for event in frame.events:
			if event.kind not in ["hit","shield"]: continue
			involved[event.from_uid] = true
			involved[event.to_uid] = true
			if not units.has(event.to_uid): continue
			var target: Dictionary = units[event.to_uid]
			var id := card_id(target)
			var ratio := float(event.value)/maxf(1.,target.pow)
			force = maxf(force,clampf(ratio*.25,0.,1.))
			if event.kind == "shield":
				var blocked := int(spent.get(id,0))
				_rub(_edit(_gear_key(id,"sh",target.sh+blocked),index),.32)
				spent[id] = blocked+1
				continue
			if ratio <= 0.: continue
			_impact(_edit(id,index),ratio)
			var gear := Gear.items(target)
			for i in gear.size():
				var key := _gear_key(id,gear[i],gear.slice(0,i).count(gear[i]))
				if _roll(cfg.get("wear_hit",10.)*ratio): _scratch(_edit(key,index),clampf(ratio*.25,0.,1.))
		for uid in involved:
			if not units.has(uid): continue
			var unit: Dictionary = units[uid]
			var id := card_id(unit)
			_participate(id,index,participants)
			var items := Gear.items(unit)
			for i in items.size():
				_participate(_gear_key(id,items[i],items.slice(0,i).count(items[i])),index,participants)
		if clash and _roll(lerpf(cfg.get("wear_field_min",10.),cfg.get("wear_field_max",50.),force)):
			var field := _edit(-100-field_id,index)
			_scratch(field,force,true)
			_rub(field,.055)
