extends GPUParticles3D

# Released grains live with the battle, independently of the departing
# print. Godot disconnects the wind signal when this node is freed.
static var grain_mesh: QuadMesh
var _camera: Camera3D
var _height: float
var _cursor_gain: float
var _age := 0.
var _battle
var _source: MeshInstance3D
var _fighter: MeshInstance3D
var _edges := PackedVector4Array()

# Use the battle's current visible prints right before drawing, including
# during slow motion and after a discard's own tween has finished. The same
# projected silhouette test protects the hand from selection sand.
func under_prints(battle, source: MeshInstance3D) -> void:
	_battle = battle
	_source = source
	_fighter = source.get_parent()
	_edges.resize(16)
	material_override = grain_mesh.material.duplicate()
	RenderingServer.frame_pre_draw.connect(_project_covers)
	tree_exiting.connect(_drop_covers,CONNECT_ONE_SHOT)
	_project_covers()

func _drop_covers() -> void:
	RenderingServer.frame_pre_draw.disconnect(_project_covers)
	_battle = null

func _project_covers() -> void:
	if not is_instance_valid(_battle) or not is_inside_tree() or is_queued_for_deletion(): return
	var table = _battle.host.table
	var size: Vector2 = _camera.get_viewport().get_visible_rect().size
	if size.x < 1. or size.y < 1.: return
	var count := 0
	# Always give the emitting stack's fighter priority as it moves away.
	var cards := [_fighter]
	for row in _battle.slot_faces:
		for face in row:
			if not is_instance_valid(face) or not face.has_meta("visible_uid"): continue
			var mesh = _battle.meshes.get(face.get_meta("visible_uid"))
			if is_instance_valid(mesh) and mesh != _fighter: cards.append(mesh)
	for sheet in _battle.attached.values():
		if is_instance_valid(sheet) and sheet != _source and sheet.visible and sheet.global_position.y > global_position.y: cards.append(sheet)
	for mesh in cards:
		if not is_instance_valid(mesh) or not mesh.is_visible_in_tree(): continue
		var quad: PackedVector2Array = table._cached_face_quad(mesh,mesh.global_transform)
		for i in 2:
			var a := quad[i*2]/size
			var b := quad[i*2+1]/size
			_edges[2*count+i] = Vector4(a.x,a.y,b.x,b.y)
		count += 1
		if count == 8: break
	material_override.set_shader_parameter("cover_edges",_edges)
	material_override.set_shader_parameter("cover_count",count)

func configure(screen, face_height_world: float, axis: Vector2, seed_value: Vector2, cursor_gain: float) -> void:
	if not grain_mesh:
		grain_mesh = QuadMesh.new()
		var mat := ShaderMaterial.new()
		mat.shader = preload("res://map/wound_dot.gdshader")
		grain_mesh.material = mat
	draw_pass_1 = grain_mesh
	visibility_aabb = AABB(Vector3.ONE*-6.,Vector3.ONE*12.)
	one_shot = true
	explosiveness = 1.
	fixed_fps = 0
	local_coords = true
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var wind = screen.hover_preview.view.wind
	_camera = screen.table.cam
	_height = face_height_world
	_cursor_gain = cursor_gain
	var ink := process_material as ShaderMaterial
	var params: Dictionary = wind.flow_parameters()
	params.erosion_axis = axis
	params.gust_seed = seed_value
	for key in params: ink.set_shader_parameter(key,params[key])
	_flow(Vector2.ZERO,Vector2.ZERO,Vector2.ZERO,1.,0.)
	wind.flow_tick.connect(_flow)
	finished.connect(queue_free, CONNECT_ONE_SHOT)
	emitting = true

func _flow(start: Vector2, finish: Vector2, breeze: Vector2, radius: float, delta: float) -> void:
	if not is_instance_valid(_camera) or not is_inside_tree() or is_queued_for_deletion(): return
	_age += delta
	var center := _camera.unproject_position(global_position)
	var depth := maxf(_camera.near,-_camera.to_local(global_position).z)
	var x := _camera.project_position(center+Vector2.RIGHT,depth)-global_position
	var y := _camera.project_position(center+Vector2.DOWN,depth)-global_position
	var inv := global_basis.inverse()
	var height := maxf(1.,_height/maxf(y.length(),.000001))
	var ink := process_material as ShaderMaterial
	ink.set_shader_parameter("pixel_x",inv*x)
	ink.set_shader_parameter("pixel_y",inv*y)
	ink.set_shader_parameter("face",Vector2.ONE*height)
	ink.set_shader_parameter("center",center)
	ink.set_shader_parameter("gust_speed",height*.38)
	ink.set_shader_parameter("clock",_age)
	ink.set_shader_parameter("previous",start)
	ink.set_shader_parameter("cursor",finish)
	ink.set_shader_parameter("breeze",breeze*_cursor_gain)
	ink.set_shader_parameter("radius",radius)
