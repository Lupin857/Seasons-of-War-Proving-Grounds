extends "res://tests/map_formation_battle_test.gd"

# The bell normally sits in a separate stage above modal screens. Place
# the same model on the shared tabletop for all three lighting passes.
func _place_bell() -> void:
	var button = screen.table_bell.button
	var anchor: Vector2 = button.position + button.ground * Vector2(76,50)
	var foot: Vector3 = screen.table._project(anchor,screen.tabletop.L.PAPER_Y)
	var across: Vector2 = screen.table.cam.unproject_position(foot+Vector3.RIGHT)-anchor
	var factor: float = 132.*button.size.x/(152.*2.87*across.x)
	var bell: Node3D = button.model.duplicate()
	screen.board.root.add_child(bell)
	bell.global_transform = Transform3D(Basis.IDENTITY.scaled(Vector3.ONE*factor),foot)
	button.hide()
	print("BELL ",anchor," foot ",foot," scale ",factor)

func run() -> void:
	seed(540314)
	root.size = Vector2i(3440,1440)
	root.content_scale_size = root.size
	var app = Lab.instantiate()
	root.add_child(app)
	await process_frame
	await process_frame
	screen = app.map_screen
	screen._reset_fixture(true)
	screen.pending_ai = true
	await create_timer(2.).timeout
	paused = true
	var args := OS.get_cmdline_user_args()
	if "--before" in args or "--after" in args:
		var pose: Transform3D = screen.table.cam.global_transform
		var tuning = screen.hover_preview.tuning
		var variants := ["before"] if "--before" in args else ["after","flat","furled"]
		if "--filter" in args: variants = ["after","hq","medium","smooth"]
		if "--edges" in args: variants = ["flat","furled","filter","hi","both","hard"]
		for label in variants:
			if label in ["flat","furled","filter","hi","both","hard"]:
				tuning._set_lighting({"light_furl":0. if label == "flat" else 1.})
			if label == "hq": tuning._set_lighting({"light_filter_quality":4})
			if label == "medium": tuning._set_lighting({"light_soft_blur":.75})
			if label == "smooth":
				var mat = screen.tabletop.layers[screen.tabletop.sheet.get_texture()]
				var shader := Shader.new()
				shader.code = mat.shader.code.replace("ALPHA = art.a;","ALPHA = step(.018,min(UV.x,1.-UV.x));").replace("if (art.a < .003) { discard; }","")
				var test = mat.duplicate()
				test.shader = shader
				for param in mat.shader.get_shader_uniform_list():
					var v = mat.get_shader_parameter(param.name)
					if v != null: test.set_shader_parameter(param.name,v)
				for node in screen.board.root.get_children():
					if node is MeshInstance3D and node.material_override == mat:
						node.material_override = test
			if label in ["filter","hi","both","hard"]:
				tuning._set_lighting({"light_resolution":4 if label in ["hi","both"] else 3,
					"light_soft_blur":1. if label in ["filter","both"] else .5,"light_soft":int(label != "hard")})
			for i in 24: await RenderingServer.frame_post_draw
			check(pose == screen.table.cam.global_transform,"Camera lock")
			print("BOARD ",label," ",pose," ",screen.table.sun.rotation_degrees," filter ",screen.lighting.effects.quality)
			check(root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://../.playtest/global-"+label+".png"))==OK,"Board image")
		paused = false
		app.queue_free()
		for i in 6: await process_frame
		quit(failures)
		return
	root.canvas_cull_mask = 0
	_place_bell()
	var cam: Transform3D = screen.table.cam.global_transform
	for site in 3:
		check(screen.board.root.has_node("Standard%d" % site),"Standard "+str(site))
	check(screen.tabletop.bowls.size()==2 and screen.tabletop.rugs.size()==2,"Bowls and rugs")
	var dir := ProjectSettings.globalize_path("res://../.playtest/")
	if "--inspect" in args:
		var trace := FileAccess.open(dir+"board-meshes.txt",FileAccess.WRITE)
		for n in root.find_children("*","MeshInstance3D",true,false):
			if not n.is_visible_in_tree() or n.get_viewport()!=root or not n.mesh: continue
			var mat = n.get_active_material(0)
			trace.store_line(str(n.get_path()," ",n.global_position," ",mat.shader.resource_path if mat is ShaderMaterial and mat.shader else mat))
		trace.close()
	for mode in 2:
		if not "--inspect" in args:
			if not check(load("res://tests/board_lighting.gd").apply_mode(screen,mode),"Board lighting"): break
		for i in 14: await RenderingServer.frame_post_draw
		check(cam == screen.table.cam.global_transform,"Locked camera")
		var tag: String = "inspect" if "--inspect" in args else ["c","revised"][mode]
		check(root.get_texture().get_image().save_png(dir+"full-"+tag+".png")==OK,"Saved "+tag)
		if "--inspect" in args: break
		if mode==0 and not "--skip-export" in args:
			if not check(load("res://tests/full_export.gd").save(screen),"Export tabletop"): break
	paused = false
	app.queue_free()
	for i in 6: await process_frame
	if not failures: print("PASS: board reference")
	quit(failures)
