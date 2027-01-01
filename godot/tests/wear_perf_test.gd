extends "res://tests/wear_studio.gd"

# Measure the same inspection surface continuously moving in the light.
func start():
	root.mode = Window.MODE_FULLSCREEN
	await super.start()
	await create_timer(.4).timeout
	for index in [0,3,3,0]:
		duels.select_view(duels.COMPARE)
		duels.inspect(index)
		var vp: RID = duels.panels[0].stage.get_viewport_rid()
		RenderingServer.viewport_set_measure_render_time(vp,true)
		var samples := []
		var gpu := []
		var then := Time.get_ticks_usec()
		for i in 90:
			tilt = Vector2(10.*sin(i*.08),-12.)
			pose()
			await RenderingServer.frame_post_draw
			var now := Time.get_ticks_usec()
			if i >= 30:
				samples.append((now-then)/1000.)
				gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(vp))
			then = now
		samples.sort()
		gpu.sort()
		print("Wear ",duels.STOPS[index]," mode ",root.mode," ",root.size," frame median/p95 ",samples[29]," ",samples[56],
			" stage GPU median/p95 ",gpu[29]," ",gpu[56]," draws ",
			Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)," MiB ",
			Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)/1048576.)
		RenderingServer.viewport_set_measure_render_time(vp,false)
	quit()
