extends RefCounted

const ATLAS := "rendering/lights_and_shadows/directional_shadow/"
const SIZES := [0,1024,2048,4096,8192]
const CAPTURE_LAYER := 1 << 19
var project_size := int(ProjectSettings.get_setting_with_override(ATLAS+"size"))
var project_16 := bool(ProjectSettings.get_setting_with_override(ATLAS+"16_bits"))
var size := project_size
var use_16 := project_16
var default_quality := int(ProjectSettings.get_setting_with_override(ATLAS+"soft_shadow_filter_quality"))
var quality := default_quality

func _filter(value: int) -> void:
	if value == quality: return
	quality = value
	RenderingServer.directional_soft_shadow_filter_set_quality(value as RenderingServer.ShadowQuality)
var probe: ReflectionProbe
var pending: Control
var tagged: Array[MeshInstance3D] = []
var dust: MultiMeshInstance2D

func _atlas(pixels: int, half_depth: bool) -> void:
	# The directional atlas is renderer-wide. Never resize on unrelated F6 edits.
	if pixels == size and half_depth == use_16: return
	size = pixels
	use_16 = half_depth
	RenderingServer.directional_shadow_atlas_set_size(size,use_16)

func apply(screen, cfg: Dictionary, enabled: bool, mode: int) -> void:
	if not is_instance_valid(dust):
		dust = preload("res://map/ambient_dust.gd").new()
		screen.add_child(dust)
	dust.configure(cfg,enabled and mode == 0)
	_filter(int(cfg.light_filter_quality) if enabled and cfg.light_filter_quality else default_quality)
	var resolution := clampi(int(cfg.light_resolution),0,SIZES.size()-1) if enabled else 0
	_atlas(SIZES[resolution] if resolution else project_size, false if enabled and cfg.get("light_shadow_32",0) else project_16)
	if not enabled or mode != 0 or not cfg.light_probe:
		_clear_probe()
		return
	if is_instance_valid(probe):
		probe.intensity = cfg.light_probe_intensity
		return
	pending = screen
	try_capture()

func table_changed(screen) -> void:
	if not is_instance_valid(probe): return
	_clear_probe()
	pending = screen
	try_capture()

func _tag(node: MeshInstance3D) -> void:
	if not node.layers & CAPTURE_LAYER:
		node.layers |= CAPTURE_LAYER
		tagged.append(node)

func try_capture() -> void:
	# Saved presets load before the table exists. Wait for the opening to settle.
	var screen = pending
	if not is_instance_valid(screen) or screen.opening.running or not is_instance_valid(screen.board.root): return
	var meshes: Array = screen.tabletop.surface_meshes.values()
	if meshes.is_empty(): return
	# Only capture the four fixed layers. Movable cards would leave stale prints.
	for node in screen.board.root.get_children():
		if node is MeshInstance3D and node.visible and node.mesh in meshes and node.material_override is ShaderMaterial and node.material_override.get_shader_parameter("surface_art") != null:
			_tag(node)
	var walnut = screen.tabletop.walnut
	if walnut.enabled and is_instance_valid(walnut.model):
		for piece in walnut.model.find_children("*","MeshInstance3D",true,false):
			_tag(piece)
	if tagged.is_empty(): return
	probe = ReflectionProbe.new()
	probe.name = "TableReflection"
	probe.update_mode = ReflectionProbe.UPDATE_ONCE
	probe.cull_mask = CAPTURE_LAYER
	probe.ambient_mode = ReflectionProbe.AMBIENT_DISABLED
	probe.box_projection = true
	probe.size = Vector3(26,5,15)
	probe.position = Vector3(0,1.5,0)
	probe.intensity = screen.hover_preview.tuning.lighting.light_probe_intensity
	screen.table.add_child(probe)
	pending = null

func _clear_probe() -> void:
	pending = null
	if is_instance_valid(probe):
		probe.hide()
		probe.queue_free()
	probe = null
	for mesh in tagged:
		if is_instance_valid(mesh): mesh.layers &= ~CAPTURE_LAYER
	tagged.clear()

func restore() -> void:
	if is_instance_valid(dust):
		dust.hide()
		dust.queue_free()
		dust = null
	_filter(default_quality)
	_clear_probe()
	_atlas(project_size,project_16)
