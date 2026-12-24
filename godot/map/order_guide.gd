extends MeshInstance3D

const Layout = preload("res://map_lab/layout.gd")
const Sand = preload("res://map/order_guide.gdshader")
const FX = preload("res://map/selection_fx.gd")
var _settings := -1

# Keep the exact input polygon. Only the effect extends beyond the drop zone.
var polygon: PackedVector2Array
var _screen: Control
var _follow_pointer := false
var _breeze := Vector2.ZERO
var _ink := ShaderMaterial.new()
var _targeted := false
var _strength := 0.0
var _fade := 0.0
var _leaving := false

func setup(screen: Control, location: int, quad: PackedVector2Array, follow_pointer: bool, height_override := 0.0) -> void:
	polygon = quad
	_screen = screen
	_follow_pointer = follow_pointer
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var parent := get_parent() as Control
	parent.visibility_changed.connect(_sync_visibility)
	_sync_visibility()

	# Project the rim onto a plane just above the destination, below the drag.
	var height := Layout.PAPER_Y + 0.005
	if height_override > 0.0:
		height = height_override
	elif location < 3:
		var field: MeshInstance3D = screen.field_cards[location].mesh
		height = field.global_position.y + Layout.TileStock.FACE_Y + 0.005
	var width := quad[0].distance_to(quad[1])
	var length := quad[0].distance_to(quad[3])
	var unit := clampf(minf(width, length) / 115.0, 0.85, 2.2)
	var half := Vector2(width, length) / (unit * 2.0)
	var extent := half + Vector2.ONE * 25.0
	var vertices := PackedVector3Array()
	var coords := PackedVector2Array()
	for i in 4:
		var uv := Vector2(-1 if i in [0,3] else 1, -1 if i < 2 else 1) * extent
		var t := (uv / half + Vector2.ONE) * 0.5
		var pixel := quad[0].lerp(quad[1], t.x).lerp(quad[3].lerp(quad[2], t.x), t.y)
		vertices.append(screen.table._project(pixel, height))
		coords.append(uv)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_TEX_UV] = coords
	arrays[Mesh.ARRAY_INDEX] = PackedInt32Array([0,1,2,0,2,3])
	var plane := ArrayMesh.new()
	plane.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_ink.shader = Sand
	_ink.set_shader_parameter("half_size", half)
	_ink.set_shader_parameter("phase", location * 1.73)
	plane.surface_set_material(0, _ink)
	mesh = plane
	_settings = FX.tune(_ink,_settings)

func _sync_visibility() -> void:
	visible = get_parent().is_visible_in_tree()

func set_targeted(value: bool) -> void:
	if _targeted == value: return
	_targeted = value

func fade_out() -> void:
	_leaving = true

func _process(delta: float) -> void:
	_fade = move_toward(_fade, 0.0 if _leaving else 1.0, delta / 0.12)
	_ink.set_shader_parameter("opacity", smoothstep(0.0, 1.0, _fade))
	if _leaving and _fade <= 0.0:
		queue_free()
		return
	_settings = FX.tune(_ink,_settings)
	_breeze = FX.wind(_screen, _ink, _breeze, delta)
	if _follow_pointer:
		set_targeted(Geometry2D.is_point_in_polygon(_screen.pointer, polygon))
	var goal := 1.0 if _targeted else 0.0
	if _strength != goal:
		_strength = move_toward(_strength, goal, delta * 11.0)
		_ink.set_shader_parameter("strength", _strength)
