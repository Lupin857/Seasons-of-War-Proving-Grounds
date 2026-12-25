extends SceneTree

const Rules = preload("res://map_rules.gd")

func _initialize() -> void:
	var rules := Rules.new(10, 72173, false)
	var placements := [["Shop", 3], ["Shop", 4], ["Produce", 3], ["Produce", 4],
		["Mobilize", 0], ["Mobilize", 1], ["Mobilize", 2], ["Mobilize", 2]]
	for i in placements.size():
		if rules.state.phase != "planning" or not rules.place_order(i % 2, placements[i][0], placements[i][1]):
			printerr("Planning ended before the fourth order per player, at placement ", i + 1)
			quit(1)
			return
	if rules.state.phase != "resolve" or rules.place_order(rules.state.active, "Shop", 3):
		printerr("Resolution must start after eight orders")
		quit(1)
		return
	print("MAP allows four orders per player before resolution")
	quit()
