extends SceneTree

# Run with Forward+ to compare the same pixels with and without the projection.
const Lab = preload("res://map_lab/map_lab.tscn")

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	if DisplayServer.get_name() == "headless":
		print("SKIP: order shadows require a renderer")
		quit()
		return
	root.size = Vector2i(1600, 900)
	root.content_scale_size = root.size
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	var app = Lab.instantiate()
	root.add_child(app)
	await process_frame
	await process_frame
	var screen = app.map_screen
	screen.pending_ai = true
	await create_timer(0.55).timeout
	var stack: Array = screen.rules.state.board.stacks[1]
	stack.clear()
	for seat in [0, 1]:
		stack.append({"action":"Produce", "seat":seat, "at":1})
	screen._focus_field(1)
	await create_timer(0.55).timeout
	var orders: Array = screen.order_meshes[1]
	var field: PackedVector2Array = screen.table._face_quad(screen.field_cards[1].mesh.global_transform)
	var lower: PackedVector2Array = screen.table._face_quad(orders[0].global_transform)
	var top: PackedVector2Array = screen.table._face_quad(orders[1].global_transform)
	await RenderingServer.frame_post_draw
	var shaded := root.get_texture().get_image()
	for card in orders:
		card.get_node("ContactShadow").hide()
	await RenderingServer.frame_post_draw
	var plain := root.get_texture().get_image()
	var field_count := 0
	var order_count := 0
	var bounds := Rect2(top[0], Vector2.ZERO)
	for point in top: bounds = bounds.expand(point)
	var region := Rect2i(bounds.grow(24)).intersection(Rect2i(Vector2i.ZERO, shaded.get_size()))
	for y in range(region.position.y, region.end.y, 2):
		for x in range(region.position.x, region.end.x, 2):
			var pixel := Vector2(x, y)
			if Geometry2D.is_point_in_polygon(pixel, top): continue
			if plain.get_pixel(x,y).get_luminance() - shaded.get_pixel(x,y).get_luminance() < 0.01: continue
			if Geometry2D.is_point_in_polygon(pixel, lower):
				order_count += 1
			elif Geometry2D.is_point_in_polygon(pixel, field):
				field_count += 1
	# Exclude isolated changes where the rectangular probes include the
	# parchment beyond rounded corners. The old projection had 0 / 115 hits.
	var passed := field_count > 300 and order_count > 300
	print("PASS" if passed else "FAIL", ": shadow samples on battlefield ", field_count, ", lower order ", order_count)
	paused = true
	var tilted: MeshInstance3D = orders[1]
	tilted.global_transform = screen.hover_preview._lean_pose(tilted,Vector2(.026,.026))
	var corners: PackedVector2Array = screen.table._face_quad(tilted.global_transform)
	var center := (corners[0]+corners[2])*.5
	for i in 4: corners[i] = corners[i].lerp(center,.1)
	for f in 4: await RenderingServer.frame_post_draw
	var clean := root.get_texture().get_image()
	tilted.get_node("ContactShadow").show()
	for f in 4: await RenderingServer.frame_post_draw
	var lean := root.get_texture().get_image()
	lean.save_png(ProjectSettings.globalize_path("res://../.playtest/tilted-order.png"))
	var stained := 0
	for y in range(region.position.y, region.end.y, 2):
		for x in range(region.position.x, region.end.x, 2):
			if not Geometry2D.is_point_in_polygon(Vector2(x,y), corners): continue
			if clean.get_pixel(x,y).get_luminance()-lean.get_pixel(x,y).get_luminance() > .02:
				stained += 1
	print("Tilted print darkened samples ",stained," at ",center)
	passed = passed and stained < 5
	paused = false
	quit(0 if passed else 1)
