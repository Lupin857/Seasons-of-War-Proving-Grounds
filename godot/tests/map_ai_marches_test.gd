extends SceneTree
const Rules = preload("res://map_rules.gd")
const Marches = preload("res://map/ai_marches.gd")
var failures := 0
func check(ok: bool, why: String) -> void:
	if not ok:
		printerr("FAIL: ",why)
		failures+=1

func fixture(seat:int,n:int,residents:int) -> Rules:
	var r := Rules.new(10,47,false)
	var s := r.state
	s.phase="move"
	s.active=seat
	s.order={"at":0,"seat":seat,"action":"Mobilize"}
	s.players[seat].units.clear()
	for i in n: s.board.add_unit(seat,"Drifter",1 if i<5 else Rules.BASES[seat])
	for i in residents: s.board.add_unit(seat,"Drifter",0)
	return r

func _initialize() -> void:
	for seat in 2:
		var game := fixture(seat,5,0)
		var groups := Marches.choices(game)
		check(groups.size()==32 and groups.back()==["pass"],"All five-unit subsets plus pass")
		for group in groups.slice(0,-1):
			check(game.can_stage_move(seat,0,group[1]),"Legal subset")
		game.state.order.pack_limit=2
		check(Marches.choices(game).size()==16,"Pack limit respected")
		var crowded := fixture(seat,10,5)
		var plans := Marches.choices(crowded)
		check(plans.size()<=57 and plans.filter(func(a):return a[0]=="move" and a[1].size()==1).size()>10,"Bounded with several keep options")
		for plan in plans:
			if plan[0]=="pass": continue
			var fresh := fixture(seat,10,5)
			check(fresh.move(plan[1],plan[2]) and fresh.at(seat,0).size()==5,"Legal overflow")
	if not failures: print("PASS: both seats, 31 groups, Pack limits and bounded overflow")
	quit(int(failures>0))
