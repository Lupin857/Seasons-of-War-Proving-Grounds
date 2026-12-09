extends SceneTree

const Rules = preload("res://map_rules.gd")

func _initialize() -> void:
	var rules := Rules.new(10, 72173)
	while rules.phase == "draft": rules.draft_unit(0)
	var placements := [["Shop", 3], ["Shop", 4], ["Produce", 3], ["Produce", 4],
		["Mobilize", 0], ["Mobilize", 1], ["Mobilize", 2], ["Mobilize", 2]]
	for i in placements.size():
		if rules.phase != "planning" or not rules.place(placements[i][0], placements[i][1]):
			printerr("Planning ended before the fourth order per player, at placement ", i + 1)
			quit(1)
			return
	if rules.phase != "resolve" or rules.place("Shop", 3):
		printerr("Resolution must start after eight orders")
		quit(1)
		return
	print("MAP allows four orders per player before resolution")
	quit()
