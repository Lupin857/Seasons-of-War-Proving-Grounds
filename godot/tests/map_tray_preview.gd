extends SceneTree
## Standalone art review. Run with --script res://tests/map_tray_preview.gd
## on the Forward+ renderer. No match commands or Shop UI are installed.
const Lab = preload("res://map_lab/map_lab.tscn")
const Layout = preload("res://map_lab/layout.gd")
const OUTPUT := "res://../.playtest/"

func _initialize() -> void:
	call_deferred("_run")

func _capture(label: String) -> void:
	for frame in 3:
		await RenderingServer.frame_post_draw
	var path := ProjectSettings.globalize_path(OUTPUT + label + ".png")
	var result := root.get_texture().get_image().save_png(path)
	if result != OK:
		push_error("Could not write " + path)
		quit(1)
		await process_frame

func _run() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("Tray review requires a real renderer")
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT))
	root.size = Vector2i(1600, 900)
	root.content_scale_size = root.size
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	var app = Lab.instantiate()
	root.add_child(app)
	await process_frame
	await process_frame
	var screen = app.map_screen
	screen.pending_ai = true
	await create_timer(0.75).timeout
	screen.content.hide()
	screen.hover_preview.reset()
	screen.hover_preview.set_process(false)
	var cam: Camera3D = screen.table.cam
	var span: Vector2 = screen.tabletop.span
	var width := span.x * 0.61
	var depth := width * 0.485
	var center: Vector3 = screen.table._project(Vector2(800, 256), 0.21)
	print("TRAY ", width, " ", depth, " center ", center)
	await _capture("Map-before")
	var model = load("res://map/merchant_tray.gd")
	if not model:
		quit(1)
		return
	var tray: Node3D = model.make(width, depth)
	screen.board.root.add_child(tray)
	tray.global_position = center
	var shadow := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(width, depth) + Vector2.ONE * 1.6
	shadow.mesh = plane
	shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var material := ShaderMaterial.new()
	material.shader = preload("res://map/tray_contact.gdshader")
	material.set_shader_parameter("span", Vector2(width, depth))
	var ray: Vector3 = -screen.table.sun.global_basis.z
	material.set_shader_parameter("light_dir", Vector2(ray.x,ray.z)/maxf(0.25,-ray.y))
	shadow.material_override = material
	tray.add_child(shadow)
	shadow.position.y = Layout.PAPER_Y + 0.006 - center.y
	await _capture("Oasis-brass-tray")
	cam.global_position = center + Vector3(1.4, 6.7, 7.7) * width / 10.0
	cam.look_at(center + Vector3(0, 0, 0.38), Vector3.UP)
	cam.fov = 39.5
	await _capture("Oasis-tray-detail")
	print("PASS tray review")
	quit()
