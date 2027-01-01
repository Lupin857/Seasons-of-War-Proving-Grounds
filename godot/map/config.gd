extends RefCounted

const CAP := 5
const BASES := [3, 4]
const BASE_NEIGHBORS := [0, 2]
const ACTIONS := ["Shop", "Mobilize", "Produce"]
const COPIES_PER_ACTION := 2
const ORDERS_PER_ROUND := 4
const SEATS := ["You", "Rival"]
const FIXTURE_FIELDS := ["Pipe Spigot", "The Ribs", "Namak River"]

static func fresh_orders() -> Dictionary:
	var pool := {}
	for action in ACTIONS: pool[action] = COPIES_PER_ACTION
	return pool
