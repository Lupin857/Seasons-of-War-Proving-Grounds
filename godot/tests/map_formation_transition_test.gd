extends "res://tests/map_formation_battle_test.gd"

func run() -> void:
	Motion.preview.animations = false
	Motion.preview.battle_sounds = false
	await stage(Vector2i(1600,900))
	var app: Node = screen
	while app.get_parent() != root:
		app = app.get_parent()
	await _exercise()
	Motion.preview.clear()
	screen = null
	app.queue_free()
	for i in 6: await process_frame
	if failures == 0: print("PASS: scenery dimming, order sand mask and combat handoff")
	quit(failures)

func _exercise() -> void:
	Motion.preview.animations = true
	var tuning = screen.hover_preview.tuning
	tuning.battle.vignette_in_ms = 1100
	tuning.battle.vignette_out_ms = 300
	tuning.battle.formation_ms = 220
	ring()
	await process_frame
	var transition = screen.battle_transition
	check(transition.shade_amount < 0.1,"Scenery starts clear")
	await create_timer(0.44).timeout
	var amount: float = transition.shade_amount
	check(amount > 0 and amount < 1,"Scenery dims during formation")
	for mat in screen.tabletop.layers.values():
		check(is_equal_approx(mat.get_shader_parameter("surroundings_dim"),amount*tuning.battle.vignette),"All table surfaces follow the transition")
	var clouds = screen.hover_preview.view.wind.gusts
	var masked := false
	for cloud in clouds:
		if not cloud.has_meta("order_match"): continue
		var cover = cloud.get_child(0)
		cover._project()
		masked = cloud.material.get_shader_parameter("card_count") >= 6
	check(masked,"Spent order sand is masked by both formation rows")
	if "--capture" in OS.get_cmdline_user_args() and DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://../.playtest/formation-sand.png"))
	if not await fight_from_bell(): return
	check(transition.shade_amount >= amount,"Battle keeps formation darkness")
	var view = screen.confirmation.playback
	for i in 240:
		if not view.entrance_active: break
		await process_frame
	view._pause_playback()
	view._seek(view.frames.size()-1,false)
	await process_frame
	await process_frame
	ring()
	# The takeover plays at the combat camera before the lens returns.
	for i in 360:
		if transition.shade_amount < 1.: break
		await process_frame
	await create_timer(0.15).timeout
	amount = transition.shade_amount
	check(amount > 0 and amount < 1,"Camera return fades the scenery dimming")
	await create_timer(0.32).timeout
	check(is_zero_approx(transition.shade_amount),"Return clears the dimming")
	for mat in screen.tabletop.layers.values():
		check(is_zero_approx(mat.get_shader_parameter("surroundings_dim")),"Cached surface clears on return")
	# The lens returns before defeated cards complete the trip to recovery.
	for i in 360:
		if not screen.resolving_motion and screen.rules.state.phase == "resolve": break
		await process_frame
	check(not screen.resolving_motion and screen.rules.state.phase == "resolve","Recovery completes before teardown")
	await create_timer(1.0).timeout
