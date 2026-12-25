extends RefCounted

# Keep the existing card and formation code's dictionary format.
static func create() -> Dictionary:
	return {"water": 0, "units": [], "recover": [], "support": [],
			"gear": [], "discard": [], "arm": 0, "sh": 0, "orders": {}}

static func gain_water(player: Dictionary, amount: int) -> void:
	player.water += amount

static func spend_water(player: Dictionary, cost: int) -> void:
	player.water -= cost
