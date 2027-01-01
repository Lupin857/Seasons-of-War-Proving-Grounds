extends RefCounted

# The board owns the scene nodes. Cache the imported assets and materials
# across redraws, but load nothing until the player selects the planks.
const MODEL_PATH := "res://art/map/table/tabletop.glb"
const COLOR_PATH := "res://art/map/table/oil-reference.png"
const RELIEF_PATH := "res://art/map/table/oil-relief.png"
var plane: MeshInstance3D
var model: Node3D
var enabled := false
var _scene: PackedScene
var _materials := {}
var _backing: StandardMaterial3D

func attach(surface: MeshInstance3D) -> void:
	plane = surface
	model = null

func set_battle_shade(strength: float) -> void:
	for key in _materials:
		_materials[key].set_shader_parameter("surroundings_dim",strength)

func _create() -> void:
	if not _scene:
		_scene = load(MODEL_PATH) as PackedScene
		_backing = StandardMaterial3D.new()
		_backing.albedo_color = Color("#251b16")
		_backing.metallic_specular = 0.
		_backing.roughness = 1.
	model = _scene.instantiate() as Node3D
	plane.get_parent().add_child(model)
	var base := plane.material_override as ShaderMaterial
	var oil: ShaderMaterial
	if _materials.is_empty():
		oil = base.duplicate() as ShaderMaterial
		var shader := Shader.new()
		shader.code = "#define OASIS_OILED_PLANKS\n" + base.shader.code
		oil.shader = shader
		oil.set_shader_parameter("surface_art",load(COLOR_PATH))
		oil.set_shader_parameter("relief_map",load(RELIEF_PATH))
		oil.set_shader_parameter("tint",Color.WHITE)
	for piece in model.find_children("*","MeshInstance3D",true,false):
		piece.cast_shadow = plane.cast_shadow
		if piece.name == &"Backing":
			# Close the joints 0.01 below the playing plane to keep light
			# out of the gap without raising the lowest plank.
			piece.position.y += .35
			piece.material_override = _backing
			continue
		if not _materials.has(piece.name):
			var plank := oil.duplicate() as ShaderMaterial
			var bounds: AABB = piece.global_transform * piece.get_aabb()
			plank.set_shader_parameter("oil_edges",Vector2(bounds.position.x,bounds.end.x))
			_materials[piece.name] = plank
		piece.material_override = _materials[piece.name]

# Return true only when a cached reflection of the table has become stale.
func apply(values: Dictionary) -> bool:
	if not is_instance_valid(plane) or not plane.is_inside_tree(): return false
	var use_planks := float(values.get("wood_planks",0.)) >= .5
	var changed := enabled != use_planks
	enabled = use_planks
	if enabled and not is_instance_valid(model): _create()
	plane.visible = not enabled
	if is_instance_valid(model): model.visible = enabled
	if not enabled: return changed
	# F6 scale .7 and brightness .8 are the approved 14-unit, untinted sample.
	# Even the widest board must stay inside the non-tiling source at minimum scale.
	var tile := maxf(5.6,20.*values.wood_scale)
	for key in _materials:
		var plank: ShaderMaterial = _materials[key]
		var edges: Vector2 = plank.get_shader_parameter("oil_edges")
		var index := str(key).trim_prefix("Board").to_int()
		var offset := Vector2(fmod(index*.381966,1.)-.5,fmod(index*.618034,1.)-.5)
		var room := .49 - (edges.y-edges.x)*.5/tile
		offset.x = clampf(offset.x*.54,-room,room) - (edges.x+edges.y)*.5/tile
		offset.y *= .09
		plank.set_shader_parameter("oil_strip_offset",offset)
		plank.set_shader_parameter("grain_scale",tile/11.2)
		plank.set_shader_parameter("wood_brightness",values.wood_brightness/.8)
		plank.set_shader_parameter("relief_strength",values.wood_relief)
		plank.set_shader_parameter("height_strength",values.wood_height)
		plank.set_shader_parameter("sheen_strength",values.wood_sheen)
	return changed
