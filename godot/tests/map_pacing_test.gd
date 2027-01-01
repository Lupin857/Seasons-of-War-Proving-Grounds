extends "res://tests/map_hand_test.gd"
# Hidden-window diagnostic only. No-swap frames still draw the scene but
# cannot be used for play. Report wall intervals as well as submission cost.
var vp: RID
var held: MeshInstance3D

func _run() -> void:
	if DisplayServer.get_name() == "headless":
		printerr("Run with -Rendered")
		quit(1)
		return
	Engine.max_fps = 0
	root.size = Vector2i(3440,1377)
	vp = root.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp,true)
	var app = Lab.instantiate()
	root.add_child(app)
	await process_frame
	await process_frame
	screen = app.map_screen
	screen.pending_ai = true
	await create_timer(1.5).timeout
	if "--drag" in OS.get_cmdline_user_args():
		held = screen.hand_meshes[0][0].mesh
		var start := visible_point(held)
		mouse(start,false,true)
		mouse(start,true)
		mouse(start+Vector2.UP*30,true,true)
		await create_timer(.45).timeout
		check(screen.drag_mesh == held,"Started actual planning drag")
	print("Window ",root.size," MSAA ",root.msaa_3d," refresh ",DisplayServer.screen_get_refresh_rate())
	if "--no-vsync" in OS.get_cmdline_user_args():
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	if "--logic" in OS.get_cmdline_user_args():
		await compare_logic(app)
	else:
		RenderingServer.set_render_loop_enabled(false)
		for present in [true,false,true,false,true]:
			await measure("swap="+str(present),true,present)
		RenderingServer.set_render_loop_enabled(true)
	if held:
		check(screen.drag_mesh == held,"Same drag remained active")
		root.gui_cancel_drag()
		await create_timer(.65).timeout
	app.queue_free()
	for i in 4: await process_frame
	quit(failures)

func compare_logic(app: Node) -> void:
	var saved := {}
	var nodes := app.find_children("*","Node",true,false)
	nodes.append(app)
	for node in nodes:
		if node.is_processing() or node.is_physics_processing():
			saved[node] = [node.is_processing(),node.is_physics_processing()]
	for cycle in 2:
		await measure("normal")
		for node in saved:
			if is_instance_valid(node):
				node.set_process(false)
				node.set_physics_process(false)
		await measure("callbacks-off")
		for node in saved:
			if is_instance_valid(node):
				node.set_process(saved[node][0])
				node.set_physics_process(saved[node][1])
		await measure("normal")
		RenderingServer.set_render_loop_enabled(false)
		await measure("render-off")
		RenderingServer.set_render_loop_enabled(true)

func measure(label:String, manual:=false, swap:=true) -> void:
	var intervals := PackedFloat64Array()
	var draw := PackedFloat64Array()
	var gpu := PackedFloat64Array()
	var slow := 0
	var last := Time.get_ticks_usec()
	for i in 200:
		await process_frame
		if held:
			var extent := root.get_visible_rect().size
			mouse(extent * Vector2(.5+.31*sin(.05*i),.52+.06*cos(.07*i)),true,true)
		var begin := Time.get_ticks_usec()
		if manual: RenderingServer.force_draw(swap,1./60.)
		var now := Time.get_ticks_usec()
		if i >= 40:
			var ms := (now-last)*.001
			if ms > 20.: slow += 1
			intervals.append(ms)
			draw.append((now-begin)*.001)
			gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(vp))
		last = now
	intervals.sort()
	draw.sort()
	gpu.sort()
	var summary := "%s vsync=%d >20ms=%d/160 interval p95=%.2f" % [label,DisplayServer.window_get_vsync_mode(),slow,intervals[151]]
	if manual: summary += " force_draw p95=%.2f" % draw[151]
	if label != "render-off":
		var calls := RenderingServer.viewport_get_render_info(vp,RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE,RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME)
		check(calls>0,"Rendered a visible scene")
		summary += " GPU p95=%.2f draws=%d" % [gpu[151],calls]
	print(summary)

