extends "res://tests/map_formation_battle_test.gd"

const Layout = preload("res://map_lab/layout.gd")

func _capture(tag: String) -> void:
	if DisplayServer.get_name() == "headless" or "--capture" not in OS.get_cmdline_user_args(): return
	await process_frame
	await RenderingServer.frame_post_draw
	var path := ProjectSettings.globalize_path("res://../.playtest/standards-" + tag + ".png")
	check(root.get_texture().get_image().save_png(path)==OK,"Saved " + tag)

func _check_markers() -> void:
	for site in 3:
		var marker: Node3D = screen.board.root.get_node_or_null("Standard%d" % site)
		if not check(is_instance_valid(marker),"Standard on occupied field %d" % site): return
		var card: MeshInstance3D = screen.field_cards[site].mesh
		var delta := marker.position - card.position
		check(is_equal_approx(delta.y,Layout.TileStock.FACE_Y),"Foot on print")
		check(delta.x < 0 and delta.x > -Layout.WORLD_CARD.x,"Opposite order fan")
		check(signf(delta.z)==(1.0 if site==0 else -1.0),"On army side")
		var hardware := marker.get_node("Brass") as MeshInstance3D
		check(hardware.mesh.get_surface_count()==1,"Single brass surface")
		var cloth := hardware.get_node("Swallowtail") as MeshInstance3D
		check(cloth.material_override.get_shader_parameter("print_face").resource_path.ends_with("blue.png" if site==0 else "red.png"),"Matching faction")
		# Bound the lowest point of the hanging cloth at rest, including the
		# full forward amplitude of its fold. Ignore the temporary landing tilt.
		var shape := cloth.mesh.get_aabb()
		var depth: float = marker.panel.drape
		var hem := Vector3(0,shape.position.y,shape.end.z+depth+.010)
		var camera := screen.table.cam as Camera3D
		var projected_hem := camera.unproject_position(marker.to_global(hem))
		var projected_base := camera.unproject_position(marker.global_position)
		check(projected_hem.y < projected_base.y,"Cloth clears the foot centre on field %d" % site)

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
	_check_markers()
	var tuning = screen.hover_preview.tuning
	for i in tuning.pages.get_tab_count():
		if tuning.pages.get_tab_title(i) == "Standards": tuning.pages.current_tab = i
	check(tuning.current_settings() == tuning.standards,"Standards save payload")
	tuning._sliders.standard_size.value = 1.2
	check(is_equal_approx(screen.board.root.get_node("Standard0").scale.x,1.2),"Live F6 scale")
	tuning._reset()
	tuning.standards_changed.emit(true)
	check(screen.board.root.get_node("Standard0/Brass").position.y > 0.0,"Replay lifts standard")
	for i in 260:
		if screen.tabletop.flags[0].elapsed < 0: break
		await process_frame
	check(screen.tabletop.flags[0].elapsed < 0,"Settled after landing")
	screen.render()
	check(screen.tabletop.flags[0].elapsed < 0,"Redraw cannot replay landing")
	await _capture("crowded")
	var flag = screen.board.root.get_node("Standard0")
	if "--capture" in OS.get_cmdline_user_args():
		var close := Camera3D.new()
		screen.table.add_child(close)
		var pin: Vector3 = flag.holder.to_global(Vector3(0,flag.BAR_Y-.09,0))
		close.environment = screen.table.cam.environment
		close.global_position = pin+Vector3(.28,.59,.96)*flag.scale.x
		close.look_at(pin)
		close.fov = 24.
		close.make_current()
		await _capture("loops")
		close.global_position = pin+Vector3(1.1,.63,.38)*flag.scale.x
		close.look_at(pin)
		await _capture("loops-side")
		screen.table.cam.make_current()
		close.queue_free()
	var centre: Vector2 = screen.table.cam.unproject_position(flag.holder.to_global(flag.HANG+flag.panel.points[flag.panel.MID]))
	var probe := centre+Vector2(80,0)
	flag.gust = Vector2.ZERO
	tuning._sliders.standard_reach.value = 45
	flag._airflow(probe,probe+Vector2.RIGHT,Vector2(800,0),500.)
	check(flag.gust == Vector2.ZERO,"Narrow reach ignores distant motion despite wide sand radius")
	tuning._sliders.standard_reach.value = 230
	flag._airflow(probe,probe+Vector2.RIGHT,Vector2(800,0),1.)
	check(flag.gust.length() > 0.,"Wide reach responds independently of sand radius")
	flag.gust = Vector2.ZERO
	tuning._sliders.standard_reach.value = 120
	screen.hover_preview.view.wind.previous = centre-Vector2(80,0)
	var initial: Vector3 = flag.panel.points[-1]
	for i in 9:
		screen.pointer = centre+Vector2((i-4)*16,0)
		await process_frame
	var shift := initial.distance_to(flag.panel.points[-1])
	check(shift>.016,"Sand wind reaches hem (%f)" % shift)
	await _capture("gust")
	tuning._sliders.standard_size.value = tuning._sliders.standard_size.max_value
	var held: MeshInstance3D = screen.hand_meshes[0][0].mesh
	var table = screen.table
	var start: Vector2 = table.cam.unproject_position(held.global_position)
	var top: float = screen.board.standard_clearance()
	table.begin_map_drag(held,start,top,screen.card_height*Layout.HAND_SCALE)
	centre = table.cam.unproject_position(flag.holder.to_global(flag.HANG))
	table._track_drag(centre)
	for frame in 25: table._follow_held(1./60.)
	check(held.global_position.y-table._low_edge_depth(held.global_basis)>top,"Carried card clears tallest finial")
	check(held.global_basis.get_scale().is_equal_approx(screen.board.stock_scale()),"Card retains size over standard")
	await _capture("clearance")
	table.end_map_drag(false)
	tuning._reset()
	screen.render()
	var test := preload("res://map/banner_panel.gd").new()
	test.reset(.14)
	var rest := test.points.duplicate()
	check(rest[8].y < -.015 and rest[6].y == 0.,"Slack between loops")
	var clearance := true
	var strain := 0.
	for i in 360:
		test.advance(1./60,Vector2(25,-25) if i<40 else Vector2.ZERO,8.,65.)
		for k in test.PINS: clearance = clearance and test.points[k].distance_to(rest[k]) < .018
		for p in test.points: clearance = clearance and p.z+preload("res://map/army_standard.gd").HANG.z > .019
		for row in test.H-1:
			for col in test.W:
				var k := row*test.W+col
				var down := test.points[k+test.W]-test.points[k]
				if col<test.W-1:
					var right := test.points[k+1]-test.points[k]
					clearance = clearance and down.cross(right).z > 0
				strain = maxf(strain,down.length()/rest[k].distance_to(rest[k+test.W]))
	check(clearance and strain < 1.05,"Pinned seam, pole clearance and stretch ratio %f" % strain)
	check(not test.awake,"Cloth sleeps after wind")
	test.reset(0.)
	flag = screen.board.root.get_node("Standard0")
	for k in test.PINS:
		var seam: Vector3 = flag.HANG+test.points[k]
		check(is_equal_approx(seam.z,flag.BAR.z) and seam.y < flag.BAR.y,"Gravity puts seam directly under rod")
		check(is_equal_approx(test.points[k].z,test.points[k+8*test.W].z),"No forward kick at rest")
	var still := test.points[-1]
	var drift := 0.
	for frame in 600:
		test.advance(1./60,test.breeze(1./60,0.),8.,65.)
		drift = maxf(drift,still.distance_to(test.points[-1]))
	check(drift > .002 and drift < .085,"Idle hem travel %f" % drift)
	var sweep: Vector2 = screen.table.cam.unproject_position(flag.holder.to_global(flag.HANG+flag.panel.points[test.MID]))
	flag._airflow(sweep-Vector2.RIGHT*10.,sweep,Vector2(500,0),120.)
	flag.card_pass(sweep-Vector2.RIGHT*10.,sweep,Vector2(500,0),60.)
	check(flag.gust.length()>0. and flag.card_gust.length()>flag.gust.length(),"Card pushes harder than cursor")

	root.size = Vector2i(3440,1440)
	root.content_scale_size = root.size
	await process_frame
	screen.render()
	_check_markers()
	await _capture("wide")
	for unit in screen.rules.at(1,2): unit.at = Rules.BASES[1]
	screen.render()
	check(not screen.board.root.has_node("Standard2") and not screen.tabletop.flags.has(2),"Empty field cleared")
	screen.rules.add_unit(0,"Drifter",2)
	screen.render()
	check(screen.tabletop.flags[2].seat==0 and screen.tabletop.flags[2].elapsed==0,"New army gets a fresh landing")
	app.queue_free()
	for i in 6: await process_frame
	if not failures: print("PASS: Standards on both seats, live tuning, replay, redraw, ownership")
	quit(failures)
