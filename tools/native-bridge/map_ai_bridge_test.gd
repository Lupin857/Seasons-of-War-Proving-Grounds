extends "res://tests/map_native_combat_test.gd"
## Runs only in a generated project with the diagnostic extension loaded.
## Exercise both the packed API and the full Godot adapter, including losses.
const Bridge = preload("res://map/native_projection.gd")

func _check_case(f: Dictionary, catalog: Dictionary) -> bool:
	var original := var_to_bytes(f.formations)
	var gd := _resolver()
	var reference: Dictionary = gd.resolve(GAME, f.formations, catalog)
	reference.defeated_gear = gd.defeated_gear
	reference.discarded = gd.lost_equipment
	reference.water = gd.water
	reference.losses = gd.losses
	_check_landmarks(f.id, reference)
	var output := Bridge.run(f.formations,catalog)
	if output != reference or original != var_to_bytes(f.formations):
		printerr("FAIL: Native case ",f.id," ", f.formations," expected ",reference," got ",output)
		return false
	for name in ["discarded","defeated_gear"]:
		for key in output[name]:
			if typeof(key) != TYPE_INT: return false
	return not _failed

func _guards(combat: Dictionary) -> bool:
	var d := Bridge.NAMES.find("Drifter")
	var k := Bridge.NAMES.find("Katana")
	var packet := PackedInt32Array([1,7,d,0,0,0,1,8,d,0,0,0])
	var via_static := OasisCombat.resolve(packet)
	var via_class: Variant = ClassDB.class_call_static(&"OasisCombat",&"resolve",packet)
	if via_static != via_class or via_static.size()<11 or via_static[0]!=-1: return false
	via_static[0] = 99
	if via_class[0]!=-1 or OasisCombat.resolve(packet)!=via_class: return false
	var block := [
		[1,7,d,0], [1,7,99999,0,0,0,0], [1,7,k,0,0,0,0],
		[1,7,d,0,0,2,k,k,0], [1,7,d,-1,0,0,0], [1,7,d,0,0,0,0,0],
		[1,7,d,0,0,1,d,0], [6,0], [-1,0],
	]
	for arr in block:
		if not OasisCombat.resolve(PackedInt32Array(arr)).is_empty():
			printerr("FAIL: accepted malformed packet ", arr)
			return false
	var test := combat.duplicate(true)
	for pair in [["Drifter","p"],["Zweihander","lv"],["War Drums","lv"],["Field Medic","v"]]:
		var title: String = pair[0]
		var gear: bool = pair[1]=="lv"
		if Bridge._index(title,gear,test)<0: return false
		test[title][pair[1]][0]+=1
		if Bridge._index(title,gear,test)!=-1: return false
		test[title][pair[1]][0]-=1
		if Bridge._index(title,gear,test)<0: return false
	print("GUARDS 9 packets and 4 in-place catalog changes")
	return true

func _initialize() -> void:
	if Bridge.shadow_check or not OS.get_cmdline_user_args() in [PackedStringArray(), PackedStringArray(["--smoke"])]:
		printerr("FAIL: expected isolated benchmark or --smoke")
		quit(1)
		return
	var s := State.new(10, DEFAULT_SEED)
	Catalog.load_cards(s,false)
	if not _guards(s.combat):
		quit(1)
		return
	var names := _catalog_names(s)
	_directed_cases()
	for title in names.unit: _mirror("roster/" + title, [_unit(title)], [_unit("Drifter")])
	_random_cases(s.cards,names,754025,1000)
	if _failed or _cases.size()!=1160:
		quit(1)
		return
	var n := _cases.size()
	_mirror("omitted-unarmed",[{"name":"Drifter","map_id":-2}],[{"name":"Drifter","map_id":-3,"arm":1}])
	_mirror("negative-discard",[_unit("Fencer")],[{"name":"Drifter","map_id":-2,"gear":"Katana"}])
	_mirror("token-summoner",[_unit("Twin Drifters"),{"name":"Drifter","map_id":-3}],[_unit("Spineless Recruit")])
	_mirror("multiple-summons",[_unit("Twin Drifters"),_unit("Twin Drifters")],[_unit("Drifter")])
	if "--smoke" in OS.get_cmdline_user_args():
		_cases = _cases.slice(n)
	for f in _cases:
		if not _check_case(f,s.combat):
			quit(1)
			return
	if Bridge.calls != _cases.size():
		printerr("FAIL: projection count ",Bridge.calls," != ",_cases.size())
		quit(1)
		return
	print("MATCHED ",Bridge.calls)
	if "--smoke" in OS.get_cmdline_user_args():
		quit(0)
		return
	_cases.resize(n)
	var gd_us := []
	var native_us := []
	var fixtures := _cases.map(func(f): return f.formations)
	# Alternate which implementation runs first. The caller checks the full
	# outcome above so a fast failure can never count as a timing result.
	for rep in 5:
		for native in ([true,false] if rep%2==0 else [false,true]):
			var out := []
			var tick := Time.get_ticks_usec()
			if native:
				for formations in fixtures: out.append(Bridge.run(formations,s.combat))
			else:
				for formations in fixtures:
					var r := _resolver()
					var fight: Dictionary = r.resolve(GAME,formations,s.combat)
					fight.defeated_gear = r.defeated_gear
					fight.discarded = r.lost_equipment
					fight.water = r.water
					fight.losses = r.losses
					out.append(fight)
			var cost := Time.get_ticks_usec()-tick
			if out.size()!=n or out.any(func(f):return f.is_empty()):
				quit(1)
				return
			if native: native_us.append(cost)
			else: gd_us.append(cost)
	if Bridge.calls!=n*6+8:
		quit(1)
		return
	print("BRIDGE_COST ",JSON.stringify({"cases":n,"gd":gd_us,"native":native_us,"calls":Bridge.calls}))
	print("PASS full outcomes including losses and discarded gear")
	quit(0)
