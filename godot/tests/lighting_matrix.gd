extends "res://tests/board_reference.gd"

const SIDE = preload("res://tests/lab_rig.gd").SIDE
const DIR = "res://../.playtest/"
var options := OS.get_cmdline_user_args()
var original: Dictionary
var camera_pose: Transform3D

func run() -> void:
	seed(540314)
	root.mode = Window.MODE_FULLSCREEN
	await create_timer(.6).timeout
	var native := DisplayServer.screen_get_size(root.current_screen)
	print("MONITOR ",native," mode ",root.mode," size ",root.size," focus ",root.has_focus())
	if not check(root.mode == Window.MODE_FULLSCREEN and root.size == native,"Native fullscreen"):
		quit(1)
		return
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
	root.canvas_cull_mask = 0
	_place_bell()
	camera_pose = screen.table.cam.global_transform
	var tuning = screen.hover_preview.tuning
	original = tuning.lighting.duplicate()
	var lab = load("res://tests/board_lighting.gd")
	check(lab.apply_mode(screen,0),"C base")
	Engine.max_fps = 0
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(),true)
	print("SETUP ",root.size," scale ",root.scaling_3d_scale," MSAA ",root.msaa_3d," vsync ",DisplayServer.window_get_vsync_mode()," atlas ",ProjectSettings.get_setting_with_override("rendering/lights_and_shadows/directional_shadow/size"))
	check(root.scaling_3d_scale == 1. and root.msaa_3d == Viewport.MSAA_4X,"Native 4x MSAA")
	if "--monitor" in options:
		await measure("monitor",60)
	elif "--refine" in options:
		for variant in [["offset",2.,1.],["narrow",.6,.5],["balanced",1.5,.5],["middle",1.2,.75]]:
			apply_plan("current")
			var tuning_cfg: Dictionary = tuning.lighting
			tuning_cfg.light_fabric_weave = .15
			tuning_cfg.light_bias = variant[1]
			tuning_cfg.light_soft_blur = variant[2]
			tuning_cfg.light_probe = 1.
			tuning_cfg.light_probe_intensity = .6
			screen.lighting.apply(screen)
			await measure(variant[0],60)
			check(root.get_texture().get_image().save_png(ProjectSettings.globalize_path(DIR+"fx-"+variant[0]+".png"))==OK,"Refinement")
	else:
		var plans := ["off","ssao","ssil","probe","soft","current","all","1k","2k","4k","8k","32bit"]
		var quick := "--quick" in options
		for repeat in (1 if quick else 2):
			for name in plans:
				apply_plan(name)
				await measure(name,12 if quick else 126)
				if repeat == 0:
					check(root.get_texture().get_image().save_png(ProjectSettings.globalize_path(DIR+"fx-"+name+".png"))==OK,"Capture")
				if failures: break
			if failures: break
			plans.reverse()
		if not failures:
			apply_plan("current")
			for tag in ["rug","revised","bias","precision"]:
				if tag == "rug":
					tuning.lighting.light_fabric_weave = .15
					screen.lighting.apply(screen)
				elif tag == "revised":
					tuning.lighting = original.duplicate()
					check(lab.apply_mode(screen,1),"Revised")
					screen.table.sun.shadow_normal_bias = .6
				elif tag == "bias":
					screen.table.sun.shadow_normal_bias = 1.5
				else:
					screen.table.sun.shadow_normal_bias = .6
					RenderingServer.directional_shadow_atlas_set_size(4096,false)
				for i in 25: await RenderingServer.frame_post_draw
				check(root.get_texture().get_image().save_png(ProjectSettings.globalize_path(DIR+"fx-"+tag+".png"))==OK,"Diagnostic capture")
			RenderingServer.directional_shadow_atlas_set_size(screen.lighting.effects.project_size,screen.lighting.effects.project_16)
		tuning.lighting = original
		screen.lighting.apply(screen)
	RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(),false)
	paused = false
	app.queue_free()
	for i in 6: await process_frame
	if not failures: print("PASS: lighting matrix")
	quit(failures)

func apply_plan(label: String) -> void:
	var cfg := original.merged(SIDE,true)
	var atlas := int({"1k":1,"2k":2,"4k":3,"8k":4}.get(label,0))
	var all_on := label in ["all","32bit"] or atlas > 0
	for key in ["ssao","ssil","probe","soft"]:
		check(cfg.has("light_"+key),"F6 "+key)
		cfg["light_"+key] = float(all_on or label == key or (label == "current" and key in ["ssao","soft"]))
	cfg.light_resolution = atlas
	cfg.light_shadow_32 = int(label == "32bit")
	screen.hover_preview.tuning.lighting = cfg
	screen.lighting.apply(screen)
	var env: Environment = screen.map_environment
	var effects = screen.lighting.effects
	check(is_instance_valid(effects.probe) == bool(cfg.light_probe),"Probe "+label)
	if cfg.light_probe: check(effects.tagged.size() == 4,"Four static layers")
	check(effects.size == (effects.project_size if not atlas else effects.SIZES[atlas]),"Atlas")
	print("DEPTH ",label," ",effects.size," 16-bit ",effects.use_16)
	check(env.ssao_enabled == bool(cfg.light_ssao) and env.ssil_enabled == bool(cfg.light_ssil),"Occlusion and indirect "+label)
	check((screen.table.sun.light_angular_distance>0.) == bool(cfg.light_soft),"Sun "+label)
	check(camera_pose == screen.table.cam.global_transform,"Camera lock")

func measure(label: String, count: int) -> void:
	var gpu := PackedFloat64Array()
	var wall := PackedFloat64Array()
	var vp := root.get_viewport_rid()
	for i in 50: await RenderingServer.frame_post_draw
	var last := Time.get_ticks_usec()
	var total := 0.
	var late := 0
	for i in count:
		await RenderingServer.frame_post_draw
		var now := Time.get_ticks_usec()
		var dt := (now-last)*.001
		last = now
		total += dt
		if dt > 1000./60.: late += 1
		wall.append(dt)
		gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(vp))
	gpu.sort()
	wall.sort()
	var p := ceili(.95*count)-1
	print("FX ",JSON.stringify({"label":label,"n":count,"gpu":gpu[count/2],"gpu95":gpu[p],"fps":1000.*count/total,"p95":wall[p],"late":late,"focus":root.has_focus()}))
