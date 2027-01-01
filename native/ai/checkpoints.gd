extends "../map/encounters.gd"
## Replay the audited match indices through live menus, with no AI searches.
var reference: FileAccess
var calls := 0
var steps := 0

func append_text(values: Array, text: String) -> void:
	var bytes := text.to_utf8_buffer()
	values.append(bytes.size())
	for byte in bytes: values.append(byte)

func checkpoint(g) -> void:
	var state := snapshot(g.state)
	for field in g.state.board.fields:
		append_text(state,field.name)
		state.append(int(field.vp))
	state.append(g.state.round_points.size())
	for point in g.state.round_points:
		state.append_array([point.at,point.seat,point.points])
	if g.state.phase == "battle":
		append_text(state,result.reason)
		# Resolver-internal loss counters are not part of the Map result.
		for seat in 2: state.append(result.left[seat])
		for equipment in [result.defeated_gear,result.discarded]:
			state.append(equipment.size())
			var ids: Array = equipment.keys()
			ids.sort()
			for id in ids:
				state.append(id)
				state.append(equipment[id].size())
				for item in equipment[id]: append_text(state,item)
	output.store_line("S " + " ".join([g.state.rng.state,state.size()] + state))
	steps += 1

func select_command(g, seat: int) -> Array:
	var s = g.state
	var menu := Search.Formation.choices(g,seat,Policy.new()) if s.phase == "formation" else Search.choices(g,seat == 0)
	var header := reference.get_line().split(" ")
	assert(header.size() == 6 and header[0] == "R" and int(header[1]) == seat)
	assert(int(header[2]) == s.round_number and header[3] == s.phase and int(header[5]) == menu.size())
	var best := int(header[4])
	assert(best >= 0 and best < menu.size())
	for i in menu.size(): reference.get_line()
	output.store_line("M %d %d %s" % [seat,best,var_to_bytes(menu).hex_encode()])
	calls += 1
	return menu[best]

func _initialize() -> void:
	var root_path := ProjectSettings.globalize_path("res://../.playtest/native-map/")
	var seed_id := 538733
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--dev-seed="): seed_id = int(arg.get_slice("=",1))
	var prefix := "" if seed_id == 538733 else str(seed_id)+"-"
	reference = FileAccess.open(root_path+prefix+"match.trace",FileAccess.READ)
	output = FileAccess.open(root_path+prefix+"checkpoints.trace",FileAccess.WRITE)
	if reference == null or output == null:
		quit(1)
		return
	var g := Rules.new(10,seed_id,true)
	var s := g.state
	titles = s.cards.keys()
	checkpoint(g)
	while s.winner < 0 and steps < 3000:
		if s.phase == "formation":
			var teams := [select_command(g,0)[1],select_command(g,1)[1]]
			result = g.enter_battle(teams,false).battle
			checkpoint(g)
			g.finish_battle(result)
			clashes += 1
		elif s.phase == "score":
			var chooser := g.first_chooser()
			var starter := -1 if chooser < 0 else int(select_command(g,chooser)[1])
			var keep := g.strongest(g.recovering(0)).map(func(u): return u.id)
			var advanced := g.next_round(keep,chooser,starter)
			assert(advanced)
		else:
			var ok := Search.apply(g,select_command(g,s.active))
			assert(ok)
		checkpoint(g)
	var end := reference.get_line().split(" ")
	assert(end.size() == 9 and end[0] == "END" and int(end[1]) == s.round_number)
	assert(s.scores == [int(end[2]),int(end[3])] and s.winner == int(end[4]) and s.winner >= 0)
	assert(calls == int(end[5])+int(end[6]))
	output.store_line("END %d %d %d" % [calls,steps,clashes])
	output.close()
	reference.close()
	print("PASS checkpoints ",calls," decisions ",steps," states ",clashes," battles")
	quit()
