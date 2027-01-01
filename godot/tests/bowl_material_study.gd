extends SceneTree
const DIR := "res://../.playtest/bowl-stock/"
func read_map(key: String) -> Texture2D:
	var img := Image.load_from_file(ProjectSettings.globalize_path(DIR+key+".png"))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	root.size = Vector2i(600,600)
	root.content_scale_size = root.size
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.position.z = 2.35
	camera.fov = 45
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(.31,.28,.24)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color.WHITE
	camera.environment = env
	var sample := MeshInstance3D.new()
	sample.mesh = QuadMesh.new()
	sample.mesh.size = Vector2(2,2)
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = read_map("albedo")
	mat.normal_enabled = true
	mat.normal_scale = .65
	mat.normal_texture = read_map("normal")
	mat.metallic = 1.
	mat.metallic_texture = read_map("metallic")
	mat.roughness_texture = read_map("roughness")
	mat.uv1_scale = Vector3(1.4,1.4,1)
	mat.uv1_offset = Vector3(.3,.3,0)
	sample.material_override = mat
	root.add_child(sample)
	var light := DirectionalLight3D.new()
	root.add_child(light)
	light.light_energy = .14
	light.light_angular_distance = 7.
	var pair := Image.create(1200,600,false,Image.FORMAT_RGB8)
	for i in 2:
		light.rotation_degrees = Vector3(-5,-10 if i==0 else 10,0)
		for frame in 10: await RenderingServer.frame_post_draw
		var img := root.get_texture().get_image()
		img.convert(Image.FORMAT_RGB8)
		pair.blit_rect(img,Rect2i(0,0,600,600),Vector2i(i*600,0))
	print("Bowl study: same 1.4 tile under opposing lights")
	quit(pair.save_png(ProjectSettings.globalize_path("res://../.playtest/bowl-stock-light.png")))
