extends "res://tests/map_native_combat_test.gd"

# Reuse the combat reference catalog and deterministic formations. Compare
# every player-visible field, including ordered notes and temporary card IDs.
func _unit_fields(out: Array, u: Dictionary) -> void:
	assert(u.lvl == 1 and u.tr == 0 and u.sw == 0 and u.sp.is_empty())
	out.append_array([u.uid,u.map_id,u.name,u.copy,u.pow,u.dmg,u.arm,u.sh])
	_list(out,Gear.items(u))

func _list(out: Array, values: Array) -> void:
	out.append(values.size())
	out.append_array(values)

func _frame_fields(f: Dictionary) -> Array:
	var out := [f.label,f.kind]
	_list(out,f.lines)
	out.append(f.events.size())
	for e in f.events: out.append_array([e.kind,e.from_uid,e.to_uid,e.value,e.text])
	out.append(f.moves.size())
	for m in f.moves: out.append_array([m.uid,m.seat,m.kind,m.from,m.to,m.index])
	out.append(f.notes.size())
	for n in f.notes:
		assert(n.level == 1)
		out.append_array([n.source,n.uid,n.seat,n.kind,n.copy])
		_list(out,n.targets)
	for side in f.snap:
		assert(side.tail.is_empty() and side.sil == 0)
		out.append(int(side.charge != null))
		if side.charge: _unit_fields(out,side.charge)
		for pile in [side.deck,side.grave]:
			out.append(pile.size())
			for u in pile: _unit_fields(out,u)
	return out

func _write(file: FileAccess, values: Array):
	file.store_line(" ".join(values.map(func(v): return JSON.stringify(v) if v is String else str(v))))

func _initialize() -> void:
	var file = FileAccess.open(ProjectSettings.globalize_path("res://../.playtest/native-map/playback.trace"),FileAccess.WRITE)
	var state := State.new(10, DEFAULT_SEED)
	Catalog.load_cards(state,false)
	var names := _catalog_names(state)
	_directed_cases()
	for title in names.unit:
		_mirror("roster/"+title,[_unit(title)],[_unit("Drifter")])
	_random_cases(state.cards,names,813697,128)
	assert(not _failed)
	var count := 0
	file.store_line(str(_cases.size()))
	for fixture in _cases:
		var input := [fixture.id]
		for line in fixture.formations:
			input.append(line.size())
			for u in line:
				input.append_array([u.map_id,u.name,u.arm,u.sh])
				_list(input,Gear.items(u))
		var resolver := Battle.new()
		resolver.capture_frames = true
		var r = resolver.resolve(GAME,fixture.formations,state.combat)
		input.append_array([r.winner,r.frames.size()])
		_write(file,input)
		for f in r.frames: _write(file,_frame_fields(f))
		count += r.frames.size()
	file.close()
	print("PASS playback ",_cases.size()," battles ",count," frames")
	quit()
