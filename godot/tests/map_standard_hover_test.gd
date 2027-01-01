extends "res://tests/map_formation_battle_test.gd"

func run() -> void:
	Motion.preview.animations = true
	root.size = Vector2i(1600,900)
	root.content_scale_size = root.size
	var app = Lab.instantiate()
	root.add_child(app)
	await process_frame
	await process_frame
	screen = app.map_screen
	screen._reset_fixture(true)
	screen.pending_ai = true
	var preview = screen.hover_preview
	var camera: Camera3D = screen.table.cam
	await create_timer(1.2).timeout
	var flag = screen.board.root.get_node("Standard0")
	var centre := camera.unproject_position(screen.field_cards[0].mesh.global_position)
	var foot := camera.unproject_position(flag.holder.global_position)
	var face := camera.unproject_position(flag.holder.to_global(flag.HANG+flag.panel.points[flag.BannerPanel.MID]))
	for local in [Vector3(0,.32,0),flag.BAR+Vector3.RIGHT*.26,flag.BAR-Vector3.RIGHT*.33,Vector3(0,1.45,0)]:
		check(flag.covers_pointer(camera.unproject_position(flag.holder.to_global(local))),"Brass hardware blocks hover")
	for x in flag.TABS:
		var loop: Vector3 = flag.BAR.lerp(flag.HANG,.5) + Vector3.RIGHT*x
		check(flag.covers_pointer(camera.unproject_position(flag.holder.to_global(loop))),"Cloth loop blocks hover")
	check(flag.covers_pointer(face) and flag.covers_pointer(foot),"Cloth and foot block hover")
	check(not flag.covers_pointer(centre),"Field outside marker remains hoverable")
	mouse(centre,false)
	await create_timer(.35).timeout
	check(is_instance_valid(preview.current),"Field starts preview")
	var hit := screen._front_card(foot) as Button
	mouse(foot,false)
	await create_timer(.25).timeout
	check(preview.current == null and preview.candidate == null,"Foot dismisses field preview")
	check(hit != null and screen._front_card(foot) == hit,"Underlying field still receives input")
	mouse(face,false)
	await create_timer(.25).timeout
	check(preview.current == null and preview.candidate == null,"No preview on cloth")
	mouse(centre,false)
	await create_timer(.35).timeout
	check(is_instance_valid(preview.current),"Leaving marker restores field preview")
	app.queue_free()
	for i in 6: await process_frame
	if not failures: print("PASS: Standard occlusion, dismissal, field input and hover recovery")
	quit(failures)
