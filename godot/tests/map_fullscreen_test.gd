extends "res://tests/map_hand_test.gd"

var args := OS.get_cmdline_user_args()
var card: MeshInstance3D
var post_draw := PackedInt64Array()
func record_draw() -> void:
	post_draw.append(Time.get_ticks_usec())

func toggle() -> void:
	var key := InputEventKey.new()
	key.keycode = KEY_F11
	key.pressed = true
	root.push_input(key)
	key.pressed = false
	root.push_input(key)

func _run() -> void:
	Engine.max_fps = 0
	var app = preload("res://playtest/desktop.tscn").instantiate()
	root.add_child(app)
	await process_frame
	await process_frame
	screen = app.map_screen
	screen.pending_ai = true
	RenderingServer.frame_post_draw.connect(record_draw)
	print("Frame delay ",RenderingServer.get_rendering_device().get_frame_delay())
	print("START ",DisplayServer.screen_get_size()," refresh ",DisplayServer.screen_get_refresh_rate()," queue ",ProjectSettings.get_setting_with_override("rendering/rendering_device/vsync/frame_queue_size")," images ",ProjectSettings.get_setting("rendering/rendering_device/vsync/swapchain_image_count"))
	var modes := [Window.MODE_MAXIMIZED,Window.MODE_FULLSCREEN,Window.MODE_EXCLUSIVE_FULLSCREEN]
	if "--exclusive" in args: modes = [Window.MODE_EXCLUSIVE_FULLSCREEN]
	if "--borderless" in args: modes = [Window.MODE_FULLSCREEN]
	for mode in modes:
		var prior := root.mode
		if mode == Window.MODE_EXCLUSIVE_FULLSCREEN:
			if prior == Window.MODE_FULLSCREEN:
				root.mode = Window.MODE_MAXIMIZED
				await create_timer(.6).timeout
				prior = root.mode
			toggle()
		else: root.mode = mode
		root.grab_focus()
		await create_timer(1.2).timeout
		check(root.mode == mode,"Window mode %s" % mode)
		check(root.msaa_3d == Viewport.MSAA_4X and root.scaling_3d_scale == 1. and screen.map_environment.ssao_enabled and screen.table.sun.shadow_enabled,"Native quality")
		if mode != Window.MODE_MAXIMIZED: check(root.size == DisplayServer.screen_get_size(),"Native fullscreen")
		print("MODE ",root.mode," ",root.size," focus ",root.has_focus())
		if not root.has_focus():
			for i in 600:
				await process_frame
				if root.has_focus(): break
			if not root.has_focus():
				printerr("FAIL: no focus")
				quit(1)
				return
		card = screen.hand_meshes[0][0].mesh
		var start := visible_point(card)
		mouse(start,false,true)
		mouse(start,true)
		mouse(start+Vector2.UP*30,true,true)
		await create_timer(.5).timeout
		check(screen.drag_mesh == card,"Actual hand drag")
		var plans := [[1,0],[0,0],[0,60]]
		if "--quick" in args: plans = [[1,0],[0,0]]
		if "--sync" in args: plans = [[1,0]]
		if "--off" in args: plans = [[0,0]]
		if "--caps" in args: plans = [[0,120],[0,90],[0,61],[0,60],[1,60]]
		if "--pace" in args: plans = [[1,0],[1,60],[1,120],[0,60],[0,0]]
		for plan in plans:
			DisplayServer.window_set_vsync_mode(plan[0])
			Engine.max_fps = plan[1]
			var count := 1200 if "--long" in args else 180
			await measure(3600 if "--minute" in args else count)
		check(screen.drag_mesh == card,"Drag retained")
		if "--capture" in args:
			var shot := root.get_texture().get_image()
			check(shot.save_png(ProjectSettings.globalize_path("res://../.playtest/fullscreen-%d.png" % root.mode)) == OK, "Saved validation frame")
		root.gui_cancel_drag()
		await create_timer(.65).timeout
		if mode == Window.MODE_EXCLUSIVE_FULLSCREEN:
			toggle()
			await create_timer(.6).timeout
			check(root.mode==prior,"F11 restored previous window mode")
	app.queue_free()
	RenderingServer.frame_post_draw.disconnect(record_draw)
	for i in 5: await process_frame
	quit(failures)

func measure(count:int) -> void:
	var times := PackedFloat64Array()
	var slow := 0
	var severe := 0
	var two_refreshes := 2000. / maxf(DisplayServer.screen_get_refresh_rate(), 1.)
	var lost := 0
	var total := 0.
	var last := Time.get_ticks_usec()
	post_draw.clear()
	for i in count+60:
		await process_frame
		var now := Time.get_ticks_usec()
		var elapsed := now*.000001
		mouse(root.get_visible_rect().size * Vector2(.5+.31*sin(3.*elapsed),.52+.06*cos(4.*elapsed)),true,true)
		if i>=60:
			var ms := (now-last)*.001
			times.append(ms)
			total += ms
			if ms>20.: slow += 1
			if ms>two_refreshes: severe += 1
			if not root.has_focus(): lost += 1
		last = now
	times.sort()
	check(lost == 0, "Focus retained during measurement")
	print("Beyond two refresh intervals ", severe, "/", count)
	var rendered := PackedFloat64Array()
	for i in range(60,post_draw.size()):
		rendered.append((post_draw[i]-post_draw[i-1])*.001)
	rendered.sort()
	if rendered.size()>0:
		print("POST p95/99/max %.2f %.2f %.2f" % [rendered[int(.95*rendered.size())],rendered[int(.99*rendered.size())],rendered[-1]])
	print("RESULT mode=",root.mode," vsync=",DisplayServer.window_get_vsync_mode()," cap=",Engine.max_fps," fps=%.2f p50/95/99/max %.2f %.2f %.2f %.2f late=%d/%d unfocused=%d" % [count*1000./total,times[count/2],times[ceili(count*.95)-1],times[ceili(count*.99)-1],times[-1],slow,count,lost])
