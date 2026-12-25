extends SceneTree

const View = preload("res://map/mirage_preview.gd")
const Hover = preload("res://map/hover_preview.gd")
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
	var quad := PackedVector2Array([Vector2(-50,-80),Vector2(50,-80),Vector2(50,80),Vector2(-50,80)])
	for direction in [Vector2.RIGHT,Vector2.DOWN,Vector2.LEFT,Vector2.UP]:
		check(Hover.exit_direction(quad,Vector2.ZERO,direction*300).is_equal_approx(direction), "Exit edge %s" % direction)
	check(Hover.exit_direction(quad,Vector2.ZERO,Vector2(100,-160)).is_equal_approx(Vector2(50,-80).normalized()),"Corner angle follows rectangular print")
	check(Hover.exit_direction(quad,Vector2(49,0),Vector2(51,40)).is_equal_approx(Vector2(50,20).normalized()),"Glancing exit uses crossing point, not velocity")
	for y in range(-79,80):
		var axis := Hover.exit_direction(quad,Vector2(20,y),Vector2(150,y))
		check(axis.is_equal_approx(Vector2(50,y).normalized()), "Continuous right-edge angle at %d" % y)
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
	show_card(second, 750)
	check(view.position.x < 750 and view._outgoing.visible, "Move left even when both sides fit")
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
	show_card(second, 560)
	check(view.position.x < 560 and not view._outgoing.visible, "Retain left inside center buffer")
	show_card(second, 450)
	check(view.position.x > 450 and view._outgoing.visible, "Return right beyond center buffer")
	show_card(first, 32)
	view._process(0.02)
	view.dismiss(true)
	check(not view.visible and not view._outgoing.texture and not view._stage.stock.get_surface_override_material(0), "Reset drops both faces immediately")
	show_card(second, 750)
	view._process(0.4)
	check(view.position.x < 750, "Choose fresh side after reset")
	view.exit_axis = Vector2.RIGHT
	view.dismiss()
	var grains: GPUParticles2D = view.departing
	check(view._effect.get_shader_parameter("erosion_axis") == Vector2.RIGHT and grains.process_material.get_shader_parameter("erosion_axis") == Vector2.RIGHT, "Left edge erodes first on right exit")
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
	view._process((view.timings.shimmer + view.timings.reveal * 0.5) / 1000.0)
	view.dismiss()
	check(view._effect.get_shader_parameter("gust_seed") != seed_a, "Each release varies")
	view._process(0.100)
	check(view.visible, "Partial reveal can dissipate")
	show_card(second, 450)
	check(view._outgoing.visible and view._fade_ms == 100 and view._outgoing_erosion_ms == 645,"Same-format handoff keeps the original clock")
	view._process(0.55)
	check(view.visible and not view._outgoing.visible and not view._leaving and view._stage.stock.get_surface_override_material(0) == second.get_active_material(0), "First erosion completes behind the next preview")
	var field_rect := view.beside(Rect2(400, 200, 200, 140), BOUNDS, 10.0 / 7.0, 24)
	view.present(first, field_rect, true)
	view._process(0.35)
	check(view._outgoing_erosion_ms == 645 and view._amount == 1.0, "Card turns to sand while battlefield reveals")
	check(view._outgoing.material.get_shader_parameter("dismissing"), "Outgoing print erodes")
	view._process(0.30)
	check(not view._outgoing.visible, "Old card clears on schedule")
	view.dismiss()
	view._process(0.12)
	var count: int = view.wind.gusts.size()
	show_card(second, 450)
	check(view._fade_ms == 120 and view.wind.gusts.size() == count, "Battlefield continues eroding across gap without a second cloud")
	view._process(0.53)
	check(not view._outgoing.visible and view.visible, "Card remains after battlefield erodes")
	view.dismiss()
	view._process(0.05)
	show_card(first, 270)
	view._process(0.20)
	view.dismiss()
	view._process(0.05)
	show_card(second, 600)
	check(view._older.size() == 1 and view._outgoing.visible, "Rapid third hover preserves both exits")
	view._process(0.40)
	check(view._older.is_empty() and view._outgoing.visible,"Independent erosion clocks")
	view._process(0.21)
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
	if failures == 0: print("PASS inward preview placement, center buffer, crossfade, reset")
	quit(failures)
