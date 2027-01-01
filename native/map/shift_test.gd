extends "res://tests/manual_test.gd"
## Seed 28 from the shop differential has Pack Beasts in its opening row.
## Repeat the same deal for an empty destination and an occupied one.
const Native = preload("res://native_rules.gd")
const SHIFT_SEED := 28
var native: Native

func play(action: Array, legal := true) -> bool:
	var before := client.revision
	if Search.apply(rules,action) != legal or Search.apply(native,action) != legal: return false
	if client.revision != before + int(legal) or not client.refresh(): return false
	steps += 1
	return differences().is_empty()

func shift(id: int, destination: int, legal := true) -> bool:
	if rules.can_produce_shift(id,destination) != legal: return false
	if native.can_produce_shift(id,destination) != legal: return false
	return play(["shift",id,destination],legal)

func scenario(hostile: bool) -> String:
	rules = Rules.new(10,SHIFT_SEED,true)
	native = Native.new(10,SHIFT_SEED,true)
	if not native.is_ready(): return native.failure
	client = native.client
	if not differences().is_empty(): return "deal"
	for i in 4:
		if not play(["draft",0]): return "draft"
	for i in 8:
		var seat := rules.state.active
		var order := "Produce" if i < 4 else "Shop"
		if i == 7: order = "Mobilize"
		if not play(["plan",order,0 if i == 7 else Rules.BASES[seat]]): return "planning"
	for action in [["reveal",3],["draw",1],["draw",1]]:
		if not play(action): return "draw"
	var slot := rules.shop_offers().find("Pack Beasts")
	if slot < 0 or not native.can_start_purchase(0,slot) or not play(["buy",slot,-1]): return "Pack Beasts"
	var defender: int = rules.at(1,4)[0].id
	for action in [["pass"],["reveal",0],["move",[defender]],["reveal",3],["pass"],["reveal",4],["pass"],["reveal",3]]:
		if not play(action): return str(action)
	if native.state.phase != "produce_move" or native.state.produce_moves != 2: return "grant"
	var ids := rules.at(0,3).map(func(u): return u.id)
	if ids.size() != 2 or not shift(ids[0],1,false): return "nonadjacent"
	if hostile:
		if not shift(ids[0],0) or native.state.order.get("pack_limit") != 2: return "hostile shift"
		if native.origins(0,0) != rules.origins(0,0): return "pack origins"
		if not native.can_stage_move(0,0,ids) or not rules.can_stage_move(0,0,ids): return "stage"
		if not play(["move",ids]) or native.state.phase != "formation": return "formation"
	else:
		if not shift(ids[0],2) or native.state.produce_moves != 1: return "first shift"
		if not shift(ids[1],0,false): return "route lock"
		if not shift(ids[1],2) or native.at(0,2).size() != 2: return "second shift"
		if native.state.phase != "resolve" or not native.state.pack_route.is_empty(): return "completion"
	return ""

func _initialize() -> void:
	for hostile in [false,true]:
		var error := scenario(hostile)
		if not native.close(): error += " release"
		if not error.is_empty():
			printerr("FAIL Pack Beasts ",steps," ",error)
			quit(1)
			return
	print("PASS Pack Beasts ",steps," commands, route lock and occupied destination")
	quit()
