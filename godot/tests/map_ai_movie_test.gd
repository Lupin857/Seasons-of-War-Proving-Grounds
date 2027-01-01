extends "res://tests/map_native_combat_test.gd"
# Same generated armies in both builds, including hand-curated timing races.
func _initialize() -> void:
	var state := State.new(10, DEFAULT_SEED)
	Catalog.load_cards(state, false)
	var names := _catalog_names(state)
	_directed_cases()
	for title in names.unit:
		_mirror("roster/" + title, [_unit(title)], [_unit("Drifter")])
	_random_cases(state.cards,names,754025,1000)
	var results := HashingContext.new()
	var movies := HashingContext.new()
	if results.start(HashingContext.HASH_SHA256) != OK:
		_fail("Cannot hash combat fixture")
		quit(1)
		return
	if movies.start(HashingContext.HASH_SHA256) != OK:
		_fail("Cannot hash combat fixture")
		quit(1)
		return
	var frames := 0
	for fixture in _cases:
		var seen := PackedByteArray()
		for visible in [true,false]:
			var resolver := Battle.new()
			if not visible: resolver.capture_frames = false
			var r: Dictionary = resolver.resolve(GAME, fixture.formations.duplicate(true), state.combat)
			r.defeated_gear = resolver.defeated_gear
			r.discarded = resolver.lost_equipment
			r.water = resolver.water
			r.losses = resolver.losses
			if visible:
				if r.frames.is_empty(): _fail("No playback " + str(fixture.id))
				frames += r.frames.size()
				if movies.update(var_to_bytes([fixture.id,r.frames])) != OK:
					_fail("Cannot hash combat fixture")
					quit(1)
					return
			else:
				_check_landmarks(fixture.id,r)
				if not r.frames.is_empty(): _fail("Projected playback " + str(fixture.id))
			r.erase("frames")
			if visible:
				seen = var_to_bytes(r)
				if results.update(seen) != OK:
					_fail("Cannot hash combat fixture")
					quit(1)
					return
			elif var_to_bytes(r) != seen:
				_fail("Projection mismatch " + str(fixture.id))
			if _failed:
				quit(1)
				return
	var result_hash := results.finish().hex_encode()
	var movie_hash := movies.finish().hex_encode()
	if result_hash.length() != 64 or movie_hash.length() != 64: _fail("Missing combat digest")
	var times := _measure(state.combat,3)
	print("PROJ_PARITY ",JSON.stringify({"cases":_cases.size(),"frames":frames,"result":result_hash,
		"movie":movie_hash,"samples":times,"us":_median(times)}))
	if not _failed: print("PASS projected battles match full recordings")
	quit(int(_failed))
