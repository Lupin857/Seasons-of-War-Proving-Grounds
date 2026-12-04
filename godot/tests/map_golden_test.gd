extends SceneTree
# Map rival golden test: fixed-seed matches must replay exactly. Run after any
# change to map rules, moves, the search, the imagined player or map_eval.json.
#   godot --headless --script tests/map_golden_test.gd            (check)
#   godot --headless --script tests/map_golden_test.gd -- record  (after an intended change; note it in the commit)

const Sim = preload("res://tools/map_sim.gd")
const PATH := "res://tests/map_golden.json"
const MATCHES := [[6, 101, ["hasty", "novice"], 11], [6, 102, ["novice", "imagined"], 12], [10, 103, ["heuristic", "novice"], 13]]

func _init() -> void:
	var results := []
	for spec in MATCHES:
		var record: Dictionary = Sim.play(spec[0], spec[1], spec[2], spec[3])
		record.erase("ms")
		results.append(record)
	if "record" in OS.get_cmdline_user_args():
		FileAccess.open(PATH, FileAccess.WRITE).store_string(JSON.stringify(results, "  ") + "\n")
		print("Map golden recorded")
		quit()
		return
	var expected = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	var same := JSON.stringify(expected) == JSON.stringify(JSON.parse_string(JSON.stringify(results)))
	print("Map golden: " + ("match" if same else "CHANGED\nexpected " + JSON.stringify(expected) + "\nactual   " + JSON.stringify(results)))
	quit(0 if same else 1)
