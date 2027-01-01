extends "res://tests/map_hand_test.gd"
func _run() -> void:
	root.size = Vector2i(3440,1440)
	root.content_scale_size = root.size
	var app = Lab.instantiate()
	root.add_child(app)
	await process_frame
	await process_frame
	screen = app.map_screen
	screen.pending_ai = true
	await create_timer(1.).timeout
	for valid in [false,true]:
		var card: MeshInstance3D = screen.hand_meshes[0][0].mesh
		var start := visible_point(card)
		var end: Vector2 = screen.field_cards[0].rect.get_center() if valid else Vector2(2820,310)
		mouse(start,false,true)
		mouse(start,true)
		mouse(start+Vector2.UP*26,true,true)
		for i in 22:
			mouse(start.lerp(end,(i+1.)/22.),true,true)
			await process_frame
		check(screen.drag_mesh==card,"Held card")
		var prev := Vector2.ZERO
		var previous_size := 0.
		for i in 40:
			if i==1: mouse(end,false)
			if not is_instance_valid(card): break
			var center: Vector2 = screen.table.cam.unproject_position(card.global_position)
			var quad: PackedVector2Array = screen.table._face_quad(card.global_transform)
			var height := quad[0].distance_to(quad[3])
			if i==2:
				print("First release step valid=",valid," px ",center.distance_to(prev)," size ratio ",height/previous_size)
				check(center.distance_to(prev)<45. and height<previous_size*1.025,"Continuous release at 60Hz")
			previous_size = height
			prev = center
			if not valid and i in [0,1,2,4,7,11,17,29] and "--capture" in OS.get_cmdline_user_args() and DisplayServer.get_name()!="headless":
				await RenderingServer.frame_post_draw
				var path := ProjectSettings.globalize_path("res://../.playtest/return-%d.png"%i)
				check(root.get_texture().get_image().save_png(path)==OK,"Release frame")
			await process_frame
		await create_timer(.8).timeout
	if failures==0: print("PASS: order and cancelled release continuity")
	quit(failures)
