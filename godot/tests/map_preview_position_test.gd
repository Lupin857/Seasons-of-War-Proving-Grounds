extends SceneTree

const View = preload("res://map/mirage_preview.gd")
const Stock = preload("res://card_stock.gd")
const BOUNDS := Vector2(1280, 720)
var failures := 0
var view := View.new()

func _initialize() -> void:
	call_deferred("_run")

func check(ok: bool, description: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL ", description)

func show_card(mesh: MeshInstance3D, x: float) -> void:
	var rect := view.beside(Rect2(x, 260, 110, 160), BOUNDS, 0.72, 24)
	view.present(mesh, rect, view.visible)
	view.place(rect)

func _run() -> void:
	root.size = Vector2i(BOUNDS)
	root.content_scale_size = root.size
	root.add_child(view)
	view.setup()
	# Step the animation clock explicitly, independent of rendering speed.
	view.process_mode = Node.PROCESS_MODE_DISABLED
	var first := Stock.make("res://art/map/dec22/088.png")
	var second := Stock.make("oasis-back")
	show_card(first, 370)
	view._process(0.4)
	check(view.position.x == 504, "Initial preview favors center")
	show_card(first, 620)
	view._process(0.1)
	check(view.position.x == 754 and not view._outgoing.visible, "Stay on right across center")
	var previous: Vector2 = view.position + view._image.position
	await process_frame
	await process_frame
	show_card(second, 1040)
	check(view.position.x < 1040 and view._outgoing.visible, "Move left near edge")
	view._process(0.05)
	check(view._outgoing.global_position.is_equal_approx(previous), "Old preview fades in place")
	check(is_equal_approx(view._image.modulate.a, 0.5) and is_equal_approx(view._outgoing.modulate.a, 0.5), "Equal opacity at 50 ms")
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		var old_image := view._outgoing.texture.get_image()
		var new_image := view._image.texture.get_image()
		check(old_image.get_pixelv(old_image.get_size()/2).a > 0.9, "Old print remains rendered")
		check(new_image.get_pixelv(new_image.get_size()/2).a > 0.9, "Incoming print rendered")
		check(old_image.get_data() != new_image.get_data(), "Two separate prints")
	view._process(0.05)
	check(not view._outgoing.visible and view._image.modulate.a == 1.0, "Crossfade ends at 100 ms")
	show_card(second, 450)
	check(view.position.x < 450, "Retain left after switching")
	show_card(first, 32)
	view._process(0.02)
	view.dismiss(true)
	check(not view.visible and not view._outgoing.texture and not view._stage.stock.get_surface_override_material(0), "Reset drops both faces immediately")
	show_card(second, 750)
	view._process(0.4)
	check(view.position.x < 750, "Choose fresh side after reset")
	view.dismiss()
	var grains: GPUParticles2D = view.departing
	check(is_instance_valid(grains) and grains.amount > 1000, "Whole face releases fine grains")
	var seed_a: Vector2 = grains.process_material.get_shader_parameter("gust_seed")
	check(seed_a == view._effect.get_shader_parameter("gust_seed"), "Print and sand share one erosion pattern")
	view.wind.track(Vector2(50,50), 0.016, view.timings)
	view.wind.track(Vector2(130,50), 0.016, view.timings)
	check(grains.process_material.get_shader_parameter("breeze").x > 0.0, "Mouse pushes nearby grains")
	view._process(0.640)
	check(view.visible, "Erosion in progress")
	view._process(0.005)
	check(not view.visible and not view._stage.stock.get_surface_override_material(0), "No face remains after 645 ms")
	show_card(first, 450)
	check(view.wind.gusts.has(grains), "Grains survive a fresh preview")
	check(view.position.x > 450, "Choose fresh side after normal dismissal")
	# Leave mid-reveal, then interrupt the dust with a new face.
	view._process(0.090)
	view.dismiss()
	check(view._effect.get_shader_parameter("gust_seed") != seed_a, "Each release varies")
	view._process(0.100)
	check(view.visible, "Partial reveal can dissipate")
	show_card(second, 450)
	view._process(0.55)
	check(view.visible and not view._leaving and view._stage.stock.get_surface_override_material(0) == second.get_active_material(0), "Re-entry cancels the previous exit")
	var field_rect := view.beside(Rect2(400, 200, 200, 140), BOUNDS, 10.0 / 7.0, 24)
	view.present(first, field_rect, true)
	view._process(0.22)
	check(view._outgoing_erosion_ms == 645 and view._amount == 1.0, "Card turns to sand while battlefield reveals")
	check(view._outgoing.material.get_shader_parameter("dismissing"), "Outgoing print erodes")
	view._process(0.43)
	check(not view._outgoing.visible, "Old card clears on schedule")
	view.dismiss()
	view._process(0.12)
	var count: int = view.wind.gusts.size()
	show_card(second, 450)
	check(view._fade_ms == 120 and view.wind.gusts.size() == count, "Battlefield continues eroding across gap without a second cloud")
	view._process(0.53)
	check(not view._outgoing.visible and view.visible, "Card remains after battlefield erodes")
	view.timings.dismiss = 180
	view.dismiss()
	view._process(0.12)
	check(view.visible, "Tuned dismissal starts")
	view.dismiss()
	view._process(0.061)
	check(not view.visible, "Repeated exit does not extend the tuned duration")
	show_card(first, 450)
	view._process(0.4)
	view.timings.dismiss = 0
	view.dismiss()
	check(not view.visible and not view._stage.stock.get_surface_override_material(0), "Zero dismissal clears immediately")
	view.wind.clear()
	check(view.wind.gusts.is_empty(), "Reset clears all sand")
	first.free()
	second.free()
	view.queue_free()
	await process_frame
	if failures == 0: print("PASS sticky preview placement, crossfade, reset")
	quit(failures)
