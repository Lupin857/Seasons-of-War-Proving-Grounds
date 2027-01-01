extends SceneTree

const Battle = preload("res://map/battle_effects.gd")
const Catalog = preload("res://map/catalog.gd")
const Config = preload("res://map/config.gd")
const Gear = preload("res://map/equipment.gd")
const State = preload("res://map/game_state.gd")

const DEFAULT_SEED := 107519
const DEFAULT_COUNT := 5000
const DEFAULT_REPEATS := 5
const MAP_IDS := [[301, 17, 602, 81, 12], [92, 401, 5, 37, 204]]
const GAME := {
	"map_mode": true, "raid": false, "raid_attacker": 0, "first": 0, "round": 1,
	"players": [{"caravan": {}}, {"caravan": {}}], "labels": Config.SEATS,
}

var _cases: Array[Dictionary] = []
var _failed := false

func _initialize() -> void:
	var options := {"output": "", "seed": DEFAULT_SEED, "count": DEFAULT_COUNT, "repeats": DEFAULT_REPEATS}
	for argument in OS.get_cmdline_user_args():
		var parts := argument.split("=", true, 1)
		var key := parts[0].trim_prefix("--")
		if parts.size() != 2 or not parts[0].begins_with("--") or not options.has(key):
			_fail("Unknown option '%s'. Use --output=PATH [--seed=N] [--count=N] [--repeats=N]." % argument)
			break
		if key == "output":
			options.output = parts[1]
		elif parts[1].is_valid_int():
			options[key] = parts[1].to_int()
		else:
			_fail("Expected an integer for --%s." % key)
	if options.output.is_empty() or options.count < 0 or options.repeats < 1:
		_fail("Supply --output=PATH, a nonnegative random case count and at least one timed repeat.")
	if _failed:
		quit(1)
		return

	var state := State.new(10, DEFAULT_SEED)
	Catalog.load_cards(state, false)
	var names := _catalog_names(state)
	var compact_catalog := _compact_catalog(state, names)
	if _failed:
		quit(1)
		return
	_directed_cases()
	for title in names.unit:
		_mirror("roster/" + title, [_unit(title)], [_unit("Drifter")])
	_random_cases(state.cards, names, options.seed, options.count)

	# Create the reference results and warm the same resolver before measuring it.
	var expected: Array[Dictionary] = []
	for fixture in _cases:
		var resolver := _resolver()
		var result: Dictionary = resolver.resolve(GAME, fixture.formations, state.combat)
		result.defeated_gear = resolver.defeated_gear
		result.discarded = resolver.lost_equipment
		result.water = resolver.water
		result.losses = resolver.losses
		_check_landmarks(fixture.id, result)
		expected.append(result)
	if _failed:
		quit(1)
		return

	var samples := _measure(state.combat, options.repeats)
	_write_reference(options.output, expected, compact_catalog)
	if _failed:
		quit(1)
		return
	print("BENCHMARK ", JSON.stringify({
		"cases": _cases.size(), "random_cases": options.count, "seed": options.seed,
		"unit_types": names.unit.size(), "gear_types": names.gear.size(),
		"samples_usec": samples, "median_usec": _median(samples),
	}))
	print("PASS: Wrote %d Godot Map combat references." % _cases.size())
	quit(0)

func _catalog_names(state: State) -> Dictionary:
	var names := {"unit": [], "gear": []}
	for title in state.cards:
		var kind: String = state.cards[title].kind
		if names.has(kind):
			names[kind].append(title)
	for kind in names:
		names[kind].sort()
		if names[kind].is_empty():
			_fail("Missing Map %s catalog entries." % kind)
	return names

func _compact_catalog(state: State, names: Dictionary) -> Dictionary:
	var compact := {}
	for kind in names:
		for title in names[kind]:
			if not state.combat.has(title) or not state.combat[title] is Dictionary:
				_fail("Missing combat catalog entry for %s." % title)
				continue
			var spec: Dictionary = state.combat[title]
			var is_gear = spec.get("gear", false)
			if not is_gear is bool or is_gear != (kind == "gear"):
				_fail("Combat gear flag for %s is out of sync with the Map catalog." % title)
			compact[title] = {
				"power": _catalog_number(title, spec, "p"), "value": _catalog_number(title, spec, "v"),
				"bonus": _catalog_number(title, spec, "lv"), "gear": is_gear,
			}
	return compact

func _catalog_number(title: String, spec: Dictionary, key: String) -> int:
	var values = spec.get(key, [])
	if not values is Array:
		_fail("Expected an array for %s.%s in the combat catalog." % [title, key])
		return 0
	if values.is_empty():
		return 0
	var value = values[0]
	if not (value is int or value is float):
		_fail("Expected a number for %s.%s[0] in the combat catalog." % [title, key])
		return 0
	return int(value)

func _unit(title: String, items: Array = [], arm := 0, shields := 0) -> Dictionary:
	var entry := {"name": title, "arm": arm, "sh": shields}
	Gear.assign(entry, items)
	return entry

func _add(id: String, armies: Array) -> void:
	var formations := [[], []]
	for seat in 2:
		for slot in armies[seat].size():
			var entry: Dictionary = armies[seat][slot].duplicate()
			entry.merge({"map_id": MAP_IDS[seat][slot]})
			formations[seat].append(entry)
	_cases.append({"id": id, "formations": formations})

func _mirror(id: String, one: Array, two: Array) -> void:
	_add(id + "/seat0", [one, two])
	_add(id + "/seat1", [two, one])

func _directed_cases() -> void:
	_mirror("mutual-defeat", [_unit("Drifter")], [_unit("Drifter")])
	_mirror("challenger-same-power", [_unit("Challenger")], [_unit("Challenger")])
	_mirror("challenger-snapshots-both-powers", [_unit("Challenger", [], 1)], [_unit("Challenger")])
	_mirror("challenger-repeated-charge", [_unit("Challenger", ["Dowser's Blessing"])], [_unit("Challenger")])
	_mirror("challenger-against-incumbent", [_unit("Drifter"), _unit("Challenger", ["Dowser's Blessing"])],
		[_unit("Man-at-arms", ["Katana"], 0, 1)])
	_mirror("fencer-before-underdog-might", [_unit("Fencer", [], 1)], [_unit("Sump Underdog")])
	_mirror("dread-mount-before-underdog-might", [_unit("Dread-Mount", [], 1)], [_unit("Sump Underdog")])
	_mirror("dread-mount-before-fencer-discard", [_unit("Dread-Mount", ["Katana"], 2)],
		[_unit("Fencer", ["Battle Axe"]), _unit("Field Medic", ["Buckler"])])
	_mirror("fencer-discards-stacked-gear", [_unit("Fencer", [], 3)],
		[_unit("Master Swordsman", ["Katana", "Poison Oil", "Lance"], 3)])
	_mirror("simultaneous-interceptors", [_unit("Namaki Interceptor", ["Buckler"])],
		[_unit("Namaki Interceptor", ["Katana"])])
	_mirror("rear-interceptor-before-charge", [_unit("Challenger"), _unit("Namaki Interceptor")],
		[_unit("Warden"), _unit("Namaki Interceptor")])
	_mirror("wanderer-copies-silenced-front", [_unit("Warden"), _unit("Foolish Wanderer", ["War Banner"])],
		[_unit("Namaki Interceptor", [], 1, 2), _unit("Man-at-arms")])
	_mirror("wanderer-reveals-after-failed-vanguard", [_unit("Foolish Wanderer", ["Dowser's Blessing"]),
		_unit("Outrider Drifter", ["Buckler"])], [_unit("Warden"), _unit("Novice Soldier")])
	_mirror("arsonist-wanderer-and-interceptor", [_unit("Arsonist"), _unit("Foolish Wanderer")],
		[_unit("Namaki Interceptor"), _unit("Warden")])
	_mirror("repeated-reveal-gear", [_unit("Warden", ["War Horn"]), _unit("Master Swordsman",
		["Dowser's Blessing", "Dowser's Blessing", "War Banner"]), _unit("Arsonist", ["Buckler"])],
		[_unit("Namaki Warrior", ["Healing Balm"], 3, 1), _unit("Slinger"), _unit("Field Medic")])
	_mirror("twin-drifters-and-war-drums", [_unit("Twin Drifters", ["Dowser's Blessing"], 1),
		_unit("Dowser Evangelist", ["War Drums"]), _unit("Marksman")],
		[_unit("Sump Guardsman", ["Lance"], 2), _unit("Namaki Spearfisher"), _unit("Assassin")])
	_mirror("repeated-charge-after-pre-reveal", [_unit("Warden", ["Dowser's Blessing"]),
		_unit("Master Swordsman", ["War Drums", "War Drums", "Buckler"])],
		[_unit("Arsonist", ["War Horn"], 2), _unit("Slinger", ["Battle Axe"]), _unit("Novice Soldier")])
	_mirror("charge-might-shield-exclusion", [_unit("Dowser Evangelist", [], 3),
		_unit("Master Swordsman", ["Katana", "Zweihander", "Buckler"], 2, 1)],
		[_unit("Sump Guardsman", ["Zweihander"], 2, 3), _unit("Dowser Initiate", ["War Banner"])])
	_mirror("outrider-tactician-rotation", [_unit("Tactician", ["War Horn"]), _unit("Outrider Drifter"),
		_unit("Sand Sailor"), _unit("Dowser Oracle", ["War Banner"])],
		[_unit("Warden", [], 1, 2), _unit("Namaki Warrior"), _unit("Namaki Fishmonger")])
	_mirror("sand-sailor-rotation", [_unit("Sand Sailor"), _unit("Sand Sailor", ["Buckler"]),
		_unit("Sump Guardsman")], [_unit("Warden", [], 2, 2), _unit("Slinger")])
	_mirror("sand-sailor-only-deck", [_unit("Sand Sailor"), _unit("Sand Sailor")],
		[_unit("Namaki Warrior", ["Healing Balm"], 2)])
	_mirror("tactician-rotates-revealed-marksman", [_unit("Tactician"), _unit("Marksman", ["Battle Axe"]),
		_unit("Slinger")], [_unit("Warden"), _unit("Corpse Looter")])
	_mirror("shieldbreak-simultaneous-reveals", [_unit("Namaki Spearfisher", ["War Horn"]),
		_unit("Arsonist", ["Battle Axe"], 2)], [_unit("Warden", [], 2, 3), _unit("Dowser Oracle")])
	_mirror("assassin-marksman-same-target", [_unit("Assassin"), _unit("Marksman", ["Battle Axe"])],
		[_unit("Namaki Warrior"), _unit("Field Medic", [], 2, 2)])
	_mirror("overrun-from-extra-gear", [_unit("Master Swordsman", ["Katana", "Lance", "Battle Axe"], 2)],
		[_unit("Warden", [], 0, 3), _unit("Marksman"), _unit("Dowser Oracle")])
	_mirror("overrun-while-foremost-dies", [_unit("Mounted Lancer", [], 2), _unit("Marksman")],
		[_unit("Drifter"), _unit("Namaki Warrior", ["Healing Balm"]), _unit("Field Medic")])
	_mirror("cannon-overrun-and-medic", [_unit("Scrap Cannon", ["Dowser's Blessing"]), _unit("Warden")],
		[_unit("Sump Guardsman"), _unit("Field Medic", ["Buckler"]), _unit("Shieldbreaker")])
	_mirror("medic-saves-charge", [_unit("Drifter"), _unit("Field Medic"), _unit("Corpse Looter")],
		[_unit("Namaki Warrior", [], 1), _unit("Shieldbreaker")])
	_mirror("sellsword-direct-kill", [_unit("Sellsword", [], 1)], [_unit("Drifter")])
	_mirror("sellsword-poison-kill", [_unit("Sellsword", ["Poison Oil"])],
		[_unit("Namaki Warrior"), _unit("Drifter")])
	_mirror("executioner-and-replacement", [_unit("Executioner", ["Battle Axe"]), _unit("Skeleton")],
		[_unit("Spineless Recruit", ["Katana"], 2), _unit("Master Swordsman")])
	_mirror("heirloom-passes-to-master", [_unit("Drifter", ["Heirloom Blade"]),
		_unit("Master Swordsman", ["Buckler", "War Horn"])], [_unit("Mounted Lancer", [], 1)])
	_mirror("heirloom-skips-full-and-dying", [_unit("Drifter", ["Heirloom Blade"]),
		_unit("Drifter", ["Heirloom Blade"]), _unit("Drifter", ["War Drums"]),
		_unit("Master Swordsman", ["Buckler"])], [_unit("Dread-Mount", [], 2), _unit("Sellsword")])
	_mirror("heirloom-stays-on-replacement", [_unit("Spineless Recruit", ["Heirloom Blade"]),
		_unit("Field Medic"), _unit("Skeleton")], [_unit("Arsonist", [], 3), _unit("Dread-Mount")])
	_mirror("skeleton-after-replacements", [_unit("Spineless Recruit", ["Buckler"]),
		_unit("Corpse Looter"), _unit("Skeleton", ["Dowser's Blessing"])],
		[_unit("Namaki Spearfisher", [], 2), _unit("Assassin"), _unit("Shieldbreaker")])
	var support_token := _unit("Drifter", ["Heirloom Blade"])
	support_token.map_id = -2
	_mirror("support-token-map-id", [support_token, _unit("Twin Drifters")],
		[_unit("Fencer", [], 1), _unit("Man-at-arms")])
	_mirror("stalemate-healed-rear-targets", [_unit("Assassin"), _unit("Brawler", ["Healing Balm"], 1)],
		[_unit("Assassin"), _unit("Brawler", ["Healing Balm"], 1)])

func _random_cases(cards: Dictionary, names: Dictionary, seed: int, count: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var available_units := []
	var available_gear := []
	for title in names.unit:
		var copies := 2 * Config.CAP if title == "Drifter" else int(cards[title].copies)
		for copy in copies:
			available_units.append(title)
	for title in names.gear:
		for copy in int(cards[title].copies):
			available_gear.append(title)
	for index in count:
		var candidates := available_units.duplicate()
		var items := available_gear.duplicate()
		var sizes := [index % Config.CAP + 1, floori(float(index) / Config.CAP) % Config.CAP + 1]
		var armies := [[], []]
		for seat in 2:
			for slot in sizes[seat]:
				var title: String = candidates.pop_at(rng.randi_range(0, candidates.size() - 1))
				var arm := 0 if rng.randf() < 0.5 else rng.randi_range(1, 4)
				var shields := 0 if rng.randf() < 0.6 else rng.randi_range(1, 3)
				var unit := _unit(title, [], arm, shields)
				if rng.randf() < 0.6:
					var equipped := []
					for piece in rng.randi_range(1, Gear.capacity(unit)):
						equipped.append(items.pop_at(rng.randi_range(0, items.size() - 1)))
					Gear.assign(unit, equipped)
				armies[seat].append(unit)
		_add("random/%d/%05d" % [seed, index], armies)

func _resolver() -> Battle:
	var resolver := Battle.new()
	resolver.capture_frames = false
	return resolver

func _measure(catalog: Dictionary, repeats: int) -> Array[int]:
	var samples: Array[int] = []
	var formations := _cases.map(func(fixture): return fixture.formations)
	for repeat in repeats:
		var resolvers: Array[Battle] = []
		for index in formations.size():
			resolvers.append(_resolver())
		var start := Time.get_ticks_usec()
		for index in formations.size():
			resolvers[index].resolve(GAME, formations[index], catalog)
		samples.append(Time.get_ticks_usec() - start)
	return samples

func _median(samples: Array[int]) -> float:
	var sorted := samples.duplicate()
	sorted.sort()
	var mid := floori(sorted.size() * 0.5)
	if sorted.size() % 2 == 1:
		return float(sorted[mid])
	return (sorted[mid - 1] + sorted[mid]) * 0.5

func _check_landmarks(id: String, result: Dictionary) -> void:
	if not result.frames.is_empty():
		_fail("Projected case %s recorded frames." % id)
	if id.begins_with("mutual-defeat/") and (result.winner != -1 or result.left != [0, 0]):
		_fail("Expected mutual defeat in %s." % id)
	if id.begins_with("stalemate-healed-rear-targets/") and (result.winner != -1 or result.left != [2, 2]):
		_fail("Expected both healing formations to reach the 300-step limit in %s." % id)
	if id.begins_with("sellsword-direct-kill/") and result.water != ([1, 0] if id.ends_with("seat0") else [0, 1]):
		_fail("Expected the directly lethal Sellsword attack to award Water in %s." % id)

func _write_reference(path: String, expected: Array[Dictionary], catalog: Dictionary) -> void:
	var catalog_file := FileAccess.open(path + ".catalog.json", FileAccess.WRITE)
	if catalog_file == null:
		_fail("Cannot open catalog output '%s.catalog.json': %s" % [path, error_string(FileAccess.get_open_error())])
		return
	catalog_file.store_line(JSON.stringify(catalog))
	catalog_file.flush()
	if catalog_file.get_error() != OK:
		_fail("Failed to write catalog output '%s.catalog.json'." % path)
	catalog_file.close()
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		_fail("Cannot open corpus output '%s': %s" % [path, error_string(FileAccess.get_open_error())])
		return
	for index in _cases.size():
		file.store_line(JSON.stringify(_cases[index].merged({"expected": expected[index]})))
	file.flush()
	if file.get_error() != OK:
		_fail("Failed to write corpus output '%s'." % path)
	file.close()

func _fail(message: String) -> void:
	_failed = true
	printerr("FAIL: ", message)
