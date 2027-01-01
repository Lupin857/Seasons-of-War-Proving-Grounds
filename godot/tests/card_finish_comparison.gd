extends SceneTree

# Compare the same unmarked print at three positions, flat and held.
const Lab = preload("res://map_lab/map_lab.tscn")
const L = preload("res://map_lab/layout.gd")
const Backs = preload("res://map/card_backs.gd")

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	root.size = Vector2i(1920,1080)
	root.content_scale_size = root.size
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	var app = Lab.instantiate()
	root.add_child(app)
	await process_frame
	await process_frame
	var s = app.map_screen
	s.pending_ai = true
	await create_timer(.8).timeout
	s.board.root.hide()
	var group := Node3D.new()
	s.board.add_child(group)
	var cards := []
	for row in 2:
		for x in [480,960,1440]:
			var at := Vector2(x,390+row*310)
			var card: MeshInstance3D = s.board.place_card(Rect2(at-Vector2(80,100),Vector2(160,200)),Backs.UNIT,L.CONTACT_Y+.42*row,Color.WHITE,Vector2.ZERO,group)
			if row:
				card.rotate_z(.14)
				card.set_instance_shader_parameter("held_satin",1.)
			cards.append(card)
	var cfg = s.hover_preview.tuning.lighting
	var pair := Image.create(3*244,4*260,false,Image.FORMAT_RGB8)
	for version in 2:
		RenderingServer.global_shader_parameter_set("oasis_card_window",Vector4(float(version),cfg.light_window_width,cfg.light_window_gaps,cfg.light_window_power))
		await process_frame
		await RenderingServer.frame_post_draw
		var frame := root.get_texture().get_image()
		frame.convert(Image.FORMAT_RGB8)
		var means := []
		for i in cards.size():
			var center := Vector2i(s.table.cam.unproject_position(cards[i].global_position))
			var region := Rect2i(center-Vector2i(122,130),Vector2i(244,260))
			pair.blit_rect(frame,region,Vector2i(i%3*244,(i/3+2*version)*260))
			var sum := 0.
			for x in range(-50,50,2):
				for y in range(-70,70,2):
					sum += frame.get_pixelv(center+Vector2i(x,y)).get_luminance()
			means.append(snappedf(sum/3500.,.0001))
		print("Card luminance ",version," ",means)
	var result := pair.save_png(ProjectSettings.globalize_path("res://../.playtest/native-finish.png"))
	quit(result)
