extends Node3D

const Tuning = preload("res://visual_tuning.gd")
var tuning: Dictionary = Tuning.clean()

const CardStock = preload("res://card_stock.gd")
const FACE_SIZE := CardStock.FACE_SIZE
const CARD_RADIUS := CardStock.CARD_RADIUS
const CARD_THICKNESS := CardStock.CARD_THICKNESS
var mats := {}
var card_mesh: ArrayMesh:
	get: return CardStock.mesh()


func _material(tint: String, texture_name: String = "") -> StandardMaterial3D:
	var key := tint + "|" + texture_name
	if mats.has(key): return mats[key]
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(tint)
	mat.roughness = 1.0
	mat.metallic_specular = 0.0
	if texture_name != "":
		var path := "res://art/" + texture_name + (".png" if texture_name == "medallion" else ".webp")
		if ResourceLoader.exists(path):
			mat.albedo_texture = load(path)
			mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
			if texture_name == "medallion":
				mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	mats[key] = mat
	return mat


func _plane(parent: Node3D, pos: Vector3, size: Vector2, mat: Material) -> MeshInstance3D:
	var m := PlaneMesh.new()
	m.size = size
	var n := MeshInstance3D.new()
	n.mesh = m
	n.material_override = mat
	parent.add_child(n)
	n.position = pos
	return n


func _box(parent: Node3D, pos: Vector3, size: Vector3, mat: Material) -> MeshInstance3D:
	var m := BoxMesh.new()
	m.size = size
	var n := MeshInstance3D.new()
	n.mesh = m
	n.material_override = mat
	parent.add_child(n)
	n.position = pos
	return n


func _print(parent: Node3D, words: String, pos: Vector3, px: float, color: Color) -> Label3D:
	var n := Label3D.new()
	n.text = words
	n.font = preload("res://art/type/Marcellus-Regular.ttf")
	n.font_size = 48
	n.pixel_size = px / 48.0
	n.modulate = color
	n.outline_size = 0
	n.double_sided = false
	n.rotation.x = -PI / 2
	parent.add_child(n)
	n.position = pos
	return n


func _card(parent: Node3D, card_name: String, pos: Vector3, for_pile := false) -> MeshInstance3D:
	var card := CardStock.make(card_name,for_pile)
	parent.add_child(card)
	card.position = pos
	return card


func _slab(parent: Node3D, pos: Vector3, layers: int, face_name: String, under: Array = []) -> Node3D:
	var group := Node3D.new()
	parent.add_child(group)
	group.position = pos
	for i in layers:
		var depth := layers-i
		var title := str(under[under.size()-depth]) if depth<=under.size() else face_name
		var pos_i := Vector3(-.017*mini(depth,3),i*CARD_THICKNESS,-.024*mini(depth,3))
		var sheet := _card(group,title,pos_i)
		sheet.rotation.y = sin(i*3.4)*.003
	_card(group,face_name,Vector3.UP*layers*CARD_THICKNESS)
	return group

func _disc(parent: Node3D, pos: Vector3, radius: float) -> Node3D:
	var n := Node3D.new()
	parent.add_child(n)
	n.position = pos
	var coin := CylinderMesh.new()
	coin.top_radius = radius * 0.88
	coin.bottom_radius = radius * 0.88
	coin.height = 0.034
	coin.radial_segments = 20
	var edge := MeshInstance3D.new()
	edge.mesh = coin
	edge.material_override = _material("#9e7743")
	n.add_child(edge)
	_plane(n,Vector3(0,0.019,0),Vector2.ONE * radius * 2,_material("#ffffff","medallion"))
	return n


func _fly(tween: Tween, node: Node3D, dest: Vector3, duration: float, arc: float, end_rot: = Vector3.ZERO, delay: = 0.0, tune: = true, end_scale: = Vector3.ZERO, land := false) -> void :
	var start: = node.position
	var elevation: float = arc * tuning.flight_arc if tune else arc
	var ease: float = tuning.flight_ease if tune else 1.0
	var travel_time: float = duration * tuning.flight_time if tune else duration
	var start_delay: float = delay * tuning.deal_spacing if tune else delay
	var start_rot: = node.basis.orthonormalized().get_rotation_quaternion()
	var end_basis: = Quaternion.from_euler(end_rot)
	var scaled: = end_scale != Vector3.ZERO
	var start_scale: = node.scale if scaled else Vector3.ONE
	tween.tween_method( func(t: float):
		var k: = lerpf(t, smoothstep(0.0, 1.0, t), ease)
		var arc_weight := 16.0 * t * t * (1.0 - t) * (1.0 - t)
		var travel := k
		var facing := k
		if land:
			# Bring the card over its slot before easing it down to the table.
			travel = 1.0 - (1.0 - k) * (1.0 - k)
			facing = smoothstep(0.0, 0.86, t)
		node.position = start.lerp(dest, travel)
		node.position.y = lerpf(start.y, dest.y, k) + arc_weight * elevation
		node.basis = Basis(start_rot.slerp(end_basis, facing)).scaled_local(start_scale.lerp(end_scale, travel) if scaled else Vector3.ONE)
		if land and t > 0.78 and t < 1.0:
			_settle_landing(node, (t - 0.78) / 0.22)
		, 0.0, 1.0, travel_time).set_delay(start_delay)

func _settle_landing(_node: Node3D, _progress: float) -> void:
	pass
