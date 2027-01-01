extends "res://tests/map_formation_battle_test.gd"

# Run through tools/test-map.ps1 -Rendered. --bench measures the frozen view
# without PNG readback. These measurements exclude active gameplay and input.
const Rig = preload("res://tests/lab_rig.gd")
const TAGS := ["previous", "native", "side", "balanced"]

func run() -> void:
	seed(540314)
	var bench := "--bench" in OS.get_cmdline_user_args()
	if not check(DisplayServer.get_name() != "headless", "Lighting lab requires -Rendered"):
		quit(1)
		return
	if bench:
		root.mode = Window.MODE_FULLSCREEN
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		Engine.max_fps = 0
		await create_timer(.5).timeout
		check(root.mode == Window.MODE_FULLSCREEN and root.size == DisplayServer.screen_get_size(), "Native fullscreen")
	else:
		root.size = Vector2i(3440,1440)
	root.content_scale_size = root.size
	var app = Lab.instantiate()
	root.add_child(app)
	await process_frame
	await process_frame
	screen = app.map_screen
	Motion.preview.animations = true
	screen._new_map()
	var intro = screen.opening
	if check(intro.running and intro.roll.planes.size() == 6, "Opening roll and receiver loaded"):
		intro.playing = false
		var cfg: Dictionary = intro.cfg
		var moment: float = .001 * (cfg.paper_drop_ms + cfg.paper_hold_ms + .34 * cfg.paper_ms)
		intro.seek(screen, moment)
		for i in 12: await RenderingServer.frame_post_draw
		paused = true
		var camera: Transform3D = screen.table.cam.global_transform
		var vp := root.get_viewport_rid()
		RenderingServer.viewport_set_measure_render_time(vp, bench)
		print("LIGHTING LAB ",root.size," mode ",root.mode," focus ",root.has_focus()," scale ",root.scaling_3d_scale," opening seconds ",moment)
		var sequence := [0,1,2,3,3,2,1,0] if bench else [0,1,2,3]
		if "--live-pair" in OS.get_cmdline_user_args():
			sequence = []
			var tuning = screen.hover_preview.tuning
			print("Live standards ",tuning.standards.standard_size," yaw ",tuning.standards.standard_yaw)
			for label in ["saved","balanced"]:
				if label == "balanced": tuning._balanced_board()
				intro.seek(screen,moment)
				for i in 15: await RenderingServer.frame_post_draw
				check(screen.table.cam.global_transform == camera and is_equal_approx(intro.elapsed,moment),"Locked opening")
				print(label," sun ",screen.table.sun.rotation_degrees," bias ",screen.table.sun.shadow_normal_bias)
				check(root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://../.playtest/live-roll-"+label+".png"))==OK,"Live opening")
		var study := "--shadow-study" in OS.get_cmdline_user_args()
		var reference := "--cycles-reference" in OS.get_cmdline_user_args()
		if study: sequence = [0,1,2,3,4]
		if reference:
			study = false
			sequence = [0,1]
		for mode in sequence:
			var tag: String = "" if study else TAGS[mode]
			if reference: tag = ["ref-c","ref-improved"][mode]
			if not check(Rig.apply_mode(screen,2 if study or reference else mode),"Apply "+tag): break
			if reference and mode == 1:
				if not check(load("res://tests/lab_bounce.gd").apply(screen),"Bounce variant"): break
			if study:
				tag = ["control","penumbra","bounce","block","contact"][mode]
				var env: Environment = screen.map_environment
				env.ssil_enabled = mode == 2
				env.ssil_radius = 1.0
				env.ssil_intensity = 1.0
				if mode == 1: screen.table.sun.light_angular_distance = 4.0
				if mode == 3: screen.table.sun.shadow_opacity = 1.0
				if mode == 4: _test_contact(intro.roll)
				print("STUDY ",tag," opacity ",screen.table.sun.shadow_opacity," source ",screen.table.sun.light_angular_distance," ssil ",env.ssil_enabled)
			for i in (32 if bench else 10): await RenderingServer.frame_post_draw
			check(screen.table.cam.global_transform == camera and is_equal_approx(intro.elapsed,moment),"Locked frame "+tag)
			if reference and mode == 0 and not bench and "--skip-export" not in OS.get_cmdline_user_args():
				if not check(load("res://tests/cycles_export.gd").save(screen),"Export scene C"): break
			if bench:
				await _measure(vp,tag)
			else:
				var frame := root.get_texture().get_image()
				var file := ProjectSettings.globalize_path("res://../.playtest/lab-"+tag+".png")
				check(frame.save_png(file) == OK,"Saved "+tag)
		if not bench and not sequence.is_empty(): check(Rig.apply_mode(screen,0),"Restore baseline")
		paused = false
	if intro.running: intro.finish(screen)
	app.queue_free()
	for i in 6: await process_frame
	if not failures: print("PASS: lighting lab")
	quit(failures)

# Probe on a private material. The missing sky near a cylinder falls off
# with distance from its axis. Keep the direct light and printed art intact.
func _test_contact(roll) -> void:
	for entry in roll.planes:
		if not entry.paper or entry.mat.shader != roll.Roll: continue
		var probe: ShaderMaterial = entry.mat.duplicate()
		var shader := Shader.new()
		var marker := "RIM_TINT = .72;"
		check(marker in roll.Roll.code,"Contact insertion point")
		shader.code = roll.Roll.code.replace(marker, """
			float left_to_roll = laid_length() - abs(UV.x-.5)*span.x;
			float remaining = length_of_sheet() - laid_length();
			float r = radius_at(remaining);
			float d = max(left_to_roll,0.) / max(r,.001);
			float cover = inversesqrt(1.+d*d);
			AO = 1.-.94*cover*cover*smoothstep(0.,.15,d)*smoothstep(.0,.55,remaining);
			RIM_TINT = .72;
		""")
		probe.shader = shader
		for param in roll.Roll.get_shader_uniform_list():
			var value = entry.mat.get_shader_parameter(param.name)
			if value != null: probe.set_shader_parameter(param.name,value)
		entry.node.material_override = probe

func _measure(vp: RID, tag: String) -> void:
	var gpu := PackedFloat64Array()
	var wall := PackedFloat64Array()
	var slow := 0
	var last := Time.get_ticks_usec()
	for i in 120:
		await RenderingServer.frame_post_draw
		var now := Time.get_ticks_usec()
		var ms := (now-last)*.001
		last = now
		if ms > 1000./60.: slow += 1
		wall.append(ms)
		gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(vp))
	gpu.sort()
	wall.sort()
	print("TIMING ",tag," viewport GPU median/p95 ms ",gpu[60]," ",gpu[113],
		" frame median/p95 ms ",wall[60]," ",wall[113]," over 16.67 ms ",slow,"/120")
