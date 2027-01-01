extends MeshInstance3D

const Layout = preload("res://map_lab/layout.gd")
const Sand = preload("res://map/order_guide.gdshader")
const FX = preload("res://map/selection_fx.gd")
const Tray = preload("res://map/merchant_tray.gd")
var _settings := -1

# Keep the exact input polygon. Only the effect extends beyond the drop zone.
var polygon: PackedVector2Array
var _screen: Control
var _follow_pointer := false
var _wake: FX.Wake
var _rim := PackedVector2Array()
var _tray_bead := PackedVector3Array()
var _height := 0.0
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
	var corners := PackedVector3Array()
	var field: MeshInstance3D
	var cloth := false
	if height_override > 0.0:
		height = height_override
	elif location < 3:
		field = screen.field_cards[location].mesh
		for uv in [Vector2.ZERO, Vector2.RIGHT, Vector2.ONE, Vector2.DOWN]:
			var xy: Vector2 = (uv - Vector2.ONE * 0.5) * FX.Stock.FACE_SIZE
			corners.append(field.global_transform * Vector3(xy.x, FX.RIM_Y, xy.y))
		height = corners[0].y
	elif screen.on_map and location in [3,4] and quad == screen._order_target_quad(location):
		cloth = true
		# The gear slot also uses the base location but supplies its own quad.
		# Clear the stitched seam's maximum 0.013 displacement.
		for point in screen.tabletop.rug_corners[location - 3]:
			corners.append(point + Vector3.UP * 0.014)
		height = corners[0].y
	var width := quad[0].distance_to(quad[1])
	var length := quad[0].distance_to(quad[3])
	var unit := clampf(minf(width, length) / 115.0, 0.85, 2.2)
	var half := Vector2(width, length) / (unit * 2.0)
	if field:
		half = FX.HALF_PRINT
	# Pad the halo in world space. Extrapolating a perspective-projected
	# rectangle in screen space makes the rim drift from its printed edges.
	_height = height
	_ink.shader = Sand
	if location == screen.DropReceiver.SALE:
		# Trace the crest of the rolled brass bead. The legal sale region
		# still reaches all the way out to the rectangular tray bounds.
		var edge: PackedVector3Array = screen.merchant.tray_corners
		var size := Vector2(edge[0].distance_to(edge[1]),edge[0].distance_to(edge[3]))
		var scale_unit := Tray.unit_scale(size.x,size.y)
		var inset: float = Tray.PROFILE[10].x * scale_unit
		var pixels := width / size.x / unit
		half = (size * 0.5 - Vector2.ONE * inset) * pixels
		_ink.set_shader_parameter("corner",(Tray.RADIUS - Tray.PROFILE[10].x) * scale_unit * pixels)
		for i in 4:
			corners.append(edge[i] + Vector3(1 if i in [0,3] else -1,0,1 if i < 2 else -1) * inset)
		_tray_bead = corners
	elif corners.is_empty():
		for point in quad: corners.append(screen.table._project(point, height))
	for point in corners:
		_rim.append(screen.table.cam.unproject_position(point))
	var extent := half + Vector2.ONE * 25.0
	var vertices := PackedVector3Array()
	var coords := PackedVector2Array()
	for i in 4:
		var uv := Vector2(-1 if i in [0,3] else 1, -1 if i < 2 else 1) * extent
		var t := (uv / half + Vector2.ONE) * 0.5
		vertices.append(corners[0].lerp(corners[1], t.x).lerp(corners[3].lerp(corners[2], t.x), t.y))
		coords.append(uv)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_TEX_UV] = coords
	arrays[Mesh.ARRAY_INDEX] = PackedInt32Array([0,1,2,0,2,3])
	var plane := ArrayMesh.new()
	plane.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	if field: FX.fit_print(_ink,field)
	_ink.set_shader_parameter("cloth", cloth)
	_ink.set_shader_parameter("half_size", half)
	_ink.set_shader_parameter("phase", location * 1.73)
	plane.surface_set_material(0, _ink)
	mesh = plane
	_settings = FX.tune(_ink,_settings)
	# When a click becomes a drag, or a redraw keeps the destination legal,
	# resume its glow instead of drawing two translucent rims on top of it.
	for old in screen.get_children():
		if old.get_script() == get_script() and old._leaving and old.polygon == polygon and not old.is_queued_for_deletion():
			_fade = old._fade
			_strength = old._strength
			old.hide()
			old.queue_free()
			break
	_ink.set_shader_parameter("opacity", smoothstep(0.0, 1.0, _fade))
	_ink.set_shader_parameter("strength", _strength)

func _sync_visibility() -> void:
	visible = get_parent().is_visible_in_tree()

func set_targeted(value: bool) -> void:
	if _targeted == value: return
	_targeted = value

func follow_tray(offset: Vector3, quad: PackedVector2Array) -> void:
	position = offset
	polygon = quad
	for i in _tray_bead.size():
		_rim[i] = _screen.table.cam.unproject_position(_tray_bead[i] + offset)

func fade_out() -> void:
	if _leaving: return
	_leaving = true
	_release_sand()
	# A click target normally lives under the short-lived HUD. Its mesh is
	# already in table coordinates and can finish fading after a redraw.
	if get_parent() != _screen:
		get_parent().visibility_changed.disconnect(_sync_visibility)
		reparent(_screen)
		_screen.visibility_changed.connect(_sync_visibility)

func _release_sand() -> void:
	if is_instance_valid(_wake):
		_wake.finish()
		_wake = null

func _process(delta: float) -> void:
	_fade = FX.advance_fade(_fade, not _leaving, delta)
	_ink.set_shader_parameter("opacity", smoothstep(0.0, 1.0, _fade))
	if _leaving and _fade <= 0.0:
		queue_free()
		return
	if _leaving: return
	_settings = FX.tune(_ink,_settings)
	if _follow_pointer:
		set_targeted(Geometry2D.is_point_in_polygon(_screen.pointer, polygon))
	var goal := 1.0 if _targeted else 0.0
	if _strength != goal:
		_strength = move_toward(_strength, goal, delta * 11.0)
		_ink.set_shader_parameter("strength", _strength)
	if is_visible_in_tree() and FX.Feel.values.field_sand > 0 and FX.Feel.values.density_fx > 0:
		if not is_instance_valid(_wake):
			_wake = FX.Wake.new(true)
			_screen.add_child(_wake)
		_wake.follow_guide(_screen, _rim, _height, _strength, _fade)
	elif is_instance_valid(_wake):
		_wake.queue_free()
		_wake = null

func _exit_tree() -> void:
	_release_sand()
