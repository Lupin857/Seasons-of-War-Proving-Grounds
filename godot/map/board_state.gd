extends RefCounted

const Config = preload("res://map/config.gd")

enum Removal { DISCARD, OVERFLOW, BATTLE, SALE }

var fields := []
var stacks := [[], [], [], [], []]
var next_id := 0
# Share the live rosters. A unit's "at" field is its only stored location.
var players: Array

func _init(rosters: Array) -> void:
	players = rosters

func location_of(unit: Dictionary) -> int:
	return unit.at

# The river blocks direct deployment, not movement or control.
func can_deploy(location: int) -> bool:
	return location >= 0 and location < fields.size() and fields[location].name != "Namak River"

func add_unit(seat: int, name: String, at: int) -> Dictionary:
	next_id += 1
	var unit := {"id": next_id, "name": name, "at": at, "gear": ""}
	players[seat].units.append(unit)
	return unit

func at(seat: int, location: int) -> Array:
	var found := []
	for unit in players[seat].units:
		if location_of(unit) == location: found.append(unit)
	return found

func control(location: int) -> int:
	if location >= 3: return Config.BASES.find(location)
	for seat in 2:
		for unit in players[seat].units:
			if location_of(unit) == location: return seat
	return -1

func location_name(location: int) -> String:
	if location < 3: return fields[location].name
	return "Your base" if location == Config.BASES[0] else "Rival base"

func remove_unit(seat: int, unit: Dictionary, reason: Removal) -> void:
	var player: Dictionary = players[seat]
	player.units.erase(unit)
	player.recover.erase(unit)
	if reason not in [Removal.DISCARD, Removal.SALE] and unit.name != "Drifter":
		if reason == Removal.BATTLE and "Infirmary Tent" in player.support and at(seat, Config.BASES[seat]).size() < Config.CAP:
			unit.at = Config.BASES[seat]
			player.units.append(unit)
		else: player.recover.append(unit)
	else:
		if reason != Removal.SALE and unit.name != "Drifter": player.discard.append(unit.name)
		player.gear.append_array(preload("res://map/equipment.gd").items(unit))
