extends SceneTree
# Run via tools/test-map.ps1 -Rendered. GPU times exclude desktop composition.
var viewport: RID

func _initialize() -> void:
	run.call_deferred()

func sample(label: String) -> void:
	for i in 15: await RenderingServer.frame_post_draw
	var frames := []
	var gpu := []
	var last := Time.get_ticks_usec()
	for i in 36:
		await RenderingServer.frame_post_draw
		var now := Time.get_ticks_usec()
		frames.append((now-last)/1000.)
		last = now
		gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(viewport))
	frames.sort()
	gpu.sort()
	print("PROFILE ",label," ",root.size," frame ms median/p95 %.2f %.2f gpu ms median %.2f" % [frames[18],frames[34],gpu[18]])

func run() -> void:
	if DisplayServer.get_name()=="headless":
		quit(1)
		return
	Engine.max_fps = 0
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	viewport = root.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(viewport,true)
	root.size = Vector2i(1280,720)
	root.content_scale_size = root.size
	var app = preload("res://map_lab/map_lab.tscn").instantiate()
	root.add_child(app)
	await process_frame
	await process_frame
	var s = app.map_screen
	s._reset_fixture(true)
	s.pending_ai = true
	await create_timer(2.).timeout
	var msaa := root.msaa_3d
	print("PROFILE msaa ",msaa," AO ",s.map_environment.ssao_enabled," cap ",Engine.max_fps)
	await sample("small")
	root.size = Vector2i(3440,1440)
	root.content_scale_size = root.size
	await process_frame
	s.render(true)
	await create_timer(.7).timeout
	await sample("wide")
	var seeds := {}
	for card in get_nodes_in_group(&"exposed_card_stock"):
		seeds[card] = card.get_instance_shader_parameter("wear_seed")
		card.set_instance_shader_parameter("wear_seed",-1.)
	await sample("no wear shader (%d cards)"%seeds.size())
	for card in seeds: card.set_instance_shader_parameter("wear_seed",seeds[card])
	await sample("wear restored")
	var sun: DirectionalLight3D = s.table.sun
	var diameter := sun.light_angular_distance
	sun.light_angular_distance = 0.
	await sample("hard shadows")
	sun.light_angular_distance = diameter
	await sample("soft shadows restored")
	s.map_environment.ssao_enabled = false
	await sample("no AO")
	s.map_environment.ssao_enabled = true
	await sample("AO restored")
	root.msaa_3d = Viewport.MSAA_2X
	await sample("2x MSAA")
	root.msaa_3d = Viewport.MSAA_DISABLED
	await sample("no MSAA")
	root.msaa_3d = msaa
	await sample("wide repeat")
	root.msaa_3d = Viewport.MSAA_2X
	await sample("2x repeat")
	app.queue_free()
	for i in 5: await process_frame
	quit()

