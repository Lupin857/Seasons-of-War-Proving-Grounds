extends "../map/shop.gd"
## Reuse the existing rules transcript and fixtures, recording sampled worlds
## separately. The native side reconstructs each source from seed and commands.
const World = preload("res://map/ai_world.gd")
const TreeSearch = preload("res://map/ai_tree.gd")
var search_instance := TreeSearch.new()
var samples := 0

func deal(g,key: int) -> void:
	output.store_line("G %d" % key)
	write_world(g.state,g.state.active)

func write_world(s, viewer: int) -> void:
	var key := 1009 + 7919 * samples
	var world := World.sample(s,key,viewer)
	var values := snapshot(world)
	output.store_line("W " + " ".join([viewer,key,world.rng.state,values.size()] + values))
	search_instance.viewer = viewer
	var options := TreeSearch.choices(Rules.new(world.target,1,false,world),true)
	var visible := search_instance._key(world,options)
	var probe := var_to_bytes(search_instance._world_key(world))
	for bytes in [visible,probe]:
		output.store_line("%d %d %s" % [bytes.size(),hash(bytes),bytes.hex_encode() if samples % 64 == 0 else "-"])
	samples += 1

func emit_step(g, cmds, cmd, valid := true) -> void:
	var ok := apply_cmd(g,cmd)
	assert(ok == valid)
	output.store_line("C " + " ".join(cmd + [int(ok)]))
	cmds.append(cmd)
	if not ok: return
	var s = g.state
	if s.phase == "score":
		if g.first_chooser() >= 0: write_world(s,g.first_chooser())
	elif s.phase in ["planning","shop","resolve","move","draft","produce_move"]:
		write_world(s,s.active)

func _initialize() -> void:
	output = FileAccess.open(ProjectSettings.globalize_path("res://../.playtest/native-map/positions.trace"),FileAccess.WRITE)
	if output == null:
		quit(1)
		return
	var games := 0
	for key in range(1,500):
		var g = Rules.new(10,key,true)
		if titles.is_empty(): titles = g.state.cards.keys()
		if g.state.draft.any(func(x): return x in EXCLUDED): continue
		record_game(g,games,key)
		games += 1
		if games == 16: break
	# Include draft effects and actual sales and purchases from Shop.visit.
	for key in range(1,33):
		var g = Rules.new(10,key,true)
		var s = g.state
		var cmds := []
		deal(g,key)
		for j in 4:
			emit_step(g,cmds,[0,s.active,key%s.draft.size(),0])
			if s.phase == "shop": visit(g,cmds,key+j)
		for j in 8: emit_step(g,cmds,[1,s.active,0 if j < 4 else 2,3+s.active])
		for step in 60:
			match s.phase:
				"score": break
				"resolve": emit_step(g,cmds,[2,g.exposed(s.active)[0],0,0])
				"shop": visit(g,cmds,key+step)
				"produce_move": emit_step(g,cmds,[4,0,0,0])
				_: assert(false)
		assert(s.phase == "score")
		output.store_line("E")
	output.store_line("END %d" % samples)
	output.close()
	print("PASS integrated world oracle ",samples)
	quit()
