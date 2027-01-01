extends SceneTree
const Rules = preload("res://map_rules.gd")
var errors := 0
func check(ok: bool, why: String) -> void:
	if ok: return
	errors += 1
	printerr("FAIL: ",why)

func _initialize() -> void:
	var game := Rules.new(10,47,false)
	for seat in 2:
		var p: Dictionary = game.state.players[seat]
		var home: int = Rules.BASES[seat]
		check(game.control(home) == seat and game.control(1) == -1,"base and neutral control")
		var group := game.at(seat,home)
		check(group.size() == 2 and group == p.units,"base order")
		group.pop_front()
		check(game.at(seat,home).size() == 2,"queries allocate independent lists")
		group.front().at = 1
		check(game.at(seat,1) == [p.units.back()] and game.control(1)==seat,"shared live unit")
		game.state.players[1-seat].units.front().at = 1
		check(game.control(1)==0,"first seat on contested field")
		game.state.players[1-seat].units.front().at = Rules.BASES[1-seat]
		p.units.back().at = home
		check(game.control(1)==-1,"moves leave no stale location")
	if errors == 0: print("PASS Map live board query semantics")
	quit(int(errors>0))
