extends RefCounted

# Keep the shared print plane, UVs and rounded silhouette. Extra stock extends
# down so Table's ray tests and hover projection still meet the printed face.
const Stock = preload("res://card_stock.gd")
const CARD_THICKNESS := 0.006 # ~0.33 mm across a 63 mm Map card
const FAN_STEP := 0.044 # keep clearance for moving a tilted hand across its neighbours
const FIELD_THICKNESS := 0.045
const CARD_BEVEL := 0.0008
const FIELD_BEVEL := 0.005
const FACE_Y := Stock.CARD_THICKNESS * 0.5
# An inverted sheet needs the same physical underside as its face-up pose.
const BACK_OFFSET := 2.0 * FACE_Y - CARD_THICKNESS
const EDGE = preload("res://map/pressed_edge.gdshader")

static var meshes := {}
static var edge: ShaderMaterial
static var bow_scale := 1.0
static var edge_wear := 1.0
const WEAR_TIERS := [.05,.27,.52,.8,1.]
const TIP_LIFT := .0018
const FOLD_LIFT := .0065
const PROFILE_LIMIT := 128
static var detailed: ArrayMesh
static var profiles := {}
const GROUP := &"exposed_card_stock"
const BATTLE_CORNERS := &"battle_corners"
static var battle_lift := 1.

static func set_battle_lift(value: float) -> void:
	if is_equal_approx(battle_lift,value): return
	battle_lift = value
	var tree := Engine.get_main_loop() as SceneTree
	if tree:
		for card: MeshInstance3D in tree.get_nodes_in_group(GROUP):
			if card.has_meta(BATTLE_CORNERS): _set_profile(card,card.get_meta(GROUP))

static func set_battle_corners(card: MeshInstance3D, corners: Vector4) -> void:
	if card.get_meta(BATTLE_CORNERS,Vector4.ZERO) == corners: return
	if corners == Vector4.ZERO: card.remove_meta(BATTLE_CORNERS)
	else: card.set_meta(BATTLE_CORNERS,corners)
	if card.is_in_group(GROUP): _set_profile(card,card.get_meta(GROUP))
# Lift in world units along a normalized axis. Negative lifts arch the
# middle instead. The low point always remains on the original plane.
const BOWS := [
	Vector3(1,0,.0008), Vector3(0,1,-.0012), Vector3(0,1,.0016),
	Vector3(1,0,-.0007), Vector3(0,1,.001), Vector3(1,0,-.0016),
	Vector3(0,1,.0006), Vector3(0,1,-.0017), Vector3(1,0,.0012),
	Vector3(0,1,.0019), Vector3(1,0,-.001),
	Vector3(0,1,-.004), Vector3(0,1,.003), Vector3(0,1,-.006),
	Vector3(0,1,.007), Vector3(0,1,.005),
	Vector3(1,0,-.004), Vector3(1,0,.006), Vector3(1,0,.0035),
	Vector3(.45,-.55,.005),
]

# The seed selects one resting curve independently of surface condition.
# The last component identifies the crease. Most folds have been pressed
# flat, a few retain a small lift, and a full-width crease is very rare.
static func _profile(seed_value: int) -> Vector4i:
	var s := seed_value / 65535.
	var tier := int(s >= .15) + int(s >= .55) + int(s >= .90) + int(s >= .99)
	var roll := ((seed_value * 40503 + 1731) & 65535) / 65536.
	var fold := 0
	if roll < [.0,.0,.035,.21,.55][tier]:
		fold = 1 + ((seed_value * 79) % 9)
		if tier >= 3 and roll < (.04 if tier == 4 else .003): fold = 10
	# These bits match the print shader without tying the corner to the tier.
	return Vector4i(seed_value % BOWS.size(),(seed_value >> 5) & 3,tier,fold)

static func crease_uv(seed_value: int) -> Vector4:
	return _crease(_profile(seed_value))

static func _crease(profile: Vector4i) -> Vector4:
	if profile.w == 0: return Vector4.ZERO
	var x := float(profile.y % 2)
	var y := float(profile.y >> 1)
	if profile.w == 10:
		return Vector4(0.,lerpf(y,.5,.58),1.,lerpf(y,.5,.86))
	# Both endpoints clear the rounded cut and land on adjoining edges.
	var dx := .075 + .012 * ((profile.w * 5) % 7)
	var dy := .058 + .007 * ((profile.w * 2) % 9)
	return Vector4(x + (1.-2.*x)*dx,y,x,y + (1.-2.*y)*dy)

static func set_bow_scale(tree: SceneTree, value: float, wear := 1.) -> void:
	var next := clampf(value,0.,2.)
	var strength := clampf(wear,0.,2.)
	if is_equal_approx(bow_scale,next) and is_equal_approx(edge_wear,strength): return
	bow_scale = next
	edge_wear = strength
	profiles.clear()
	for card: MeshInstance3D in tree.get_nodes_in_group(GROUP):
		_set_profile(card,card.get_meta(GROUP))

# Call only on viewer-visible faces. Do not derive a mark from a hidden ID.
# Covered stock stays planar, including backs, attachments and supply layers.
static func expose(card: MeshInstance3D, art: String, slot: int, bend := true) -> void:
	var seed_value := (art.hash() ^ (slot * 2654435761)) & 0xffff
	expose_seed(card,seed_value,bend)

static func expose_seed(card: MeshInstance3D, seed_value: int, bend := true) -> void:
	card.set_instance_shader_parameter("wear_seed",seed_value / 65535.)
	if not bend:
		flatten(card)
		return
	var profile := _profile(seed_value)
	card.set_instance_shader_parameter("wear_fold",_crease(profile))
	if not card.is_in_group(GROUP): card.add_to_group(GROUP)
	card.set_meta(GROUP,profile)
	_set_profile(card,profile)

static func flatten(card: MeshInstance3D) -> void:
	if card.has_meta(BATTLE_CORNERS): card.remove_meta(BATTLE_CORNERS)
	card.set_instance_shader_parameter("wear_fold",Vector4.ZERO)
	if not card.is_in_group(GROUP): return
	_shadow_bow(card, Vector3.ZERO)
	card.remove_from_group(GROUP)
	card.remove_meta(GROUP)
	card.mesh = meshes[false]

static func rim_lift(card: MeshInstance3D) -> float:
	if not card.is_in_group(GROUP): return 0.
	var profile: Vector4i = card.get_meta(GROUP)
	var bow: Vector3 = BOWS[profile.x]
	var tip := FOLD_LIFT if profile.w >= 7 and profile.w <= 9 else TIP_LIFT
	var bends := _bends(card)
	return absf(bow.z)*bow_scale + tip*minf(1.,edge_wear*WEAR_TIERS[profile.z]) + .012*bends[bends.max_axis_index()]

static func _bends(card: MeshInstance3D) -> Vector4:
	var tips: Vector4 = card.get_meta(BATTLE_CORNERS,Vector4.ZERO)
	return (tips*battle_lift*edge_wear).clampf(0.,1.).snappedf(.05)

# Capture the same direction and random pattern as the public print once,
# without changing the shared contact material on neighbouring cards.
static func bind_erosion(card: MeshInstance3D, ink: ShaderMaterial) -> MeshInstance3D:
	var shadow := card.get_node("ContactShadow") as MeshInstance3D
	var axis: Vector2 = ink.get_shader_parameter("erosion_axis") * ink.get_shader_parameter("span")
	var gust: Vector2 = ink.get_shader_parameter("gust_seed")
	shadow.set_instance_shader_parameter("erosion_front",Vector4(axis.x,axis.y,gust.x,gust.y))
	return shadow

static func erode(ink: ShaderMaterial, shadow: MeshInstance3D, loss: float) -> void:
	ink.set_shader_parameter("order_loss",loss)
	shadow.set_instance_shader_parameter("order_loss",loss)

static func _shadow_bow(card: MeshInstance3D, bow: Vector3) -> void:
	var shadow := card.get_node_or_null("ContactShadow") as MeshInstance3D
	if shadow: shadow.set_instance_shader_parameter("stock_bow",bow)

static func _set_profile(card: MeshInstance3D, profile: Vector4i) -> void:
	var bow: Vector3 = BOWS[profile.x]
	bow.z *= bow_scale
	_shadow_bow(card,bow)
	if bow_scale == 0.0 and edge_wear == 0.0:
		card.mesh = meshes[false]
		return
	var bends := _bends(card)
	var key: Variant = profile if bends == Vector4.ZERO else [profile,bends]
	if not profiles.has(key):
		if detailed == null: detailed = Stock.build_mesh(4,true)
		if profiles.size() >= PROFILE_LIMIT: profiles.erase(profiles.keys()[0])
		profiles[key] = _stock_mesh(CARD_THICKNESS,CARD_BEVEL,BOWS[profile.x],profile,bends)
	card.mesh = profiles[key]

static func apply(card: MeshInstance3D, field: bool) -> void:
	if not meshes.has(field):
		var thickness := FIELD_THICKNESS if field else CARD_THICKNESS
		meshes[field] = _stock_mesh(thickness, FIELD_BEVEL if field else CARD_BEVEL)
	if edge == null:
		edge = ShaderMaterial.new()
		edge.shader = EDGE
	card.mesh = meshes[field]
	card.set_surface_override_material(2, edge)

static func _stock_mesh(thickness: float, bevel: float, bow := Vector3.ZERO, profile := Vector4i.ZERO, bends := Vector4.ZERO) -> ArrayMesh:
	var source := Stock.mesh() if bow.z == 0.0 else detailed
	var axis := Vector2(bow.x,bow.y)*2./Stock.FACE_SIZE
	var lift := bow.z*bow_scale
	var strength := minf(1.,WEAR_TIERS[profile.z]*edge_wear) if bow.z != 0. else 0.
	var half := Stock.FACE_SIZE * .5
	var crease := _crease(profile)
	var folded := profile.w >= 7 and profile.w <= 9
	var span := Vector2(absf(crease.x-crease.z),absf(crease.y-crease.w))*Stock.FACE_SIZE
	var hinge := Vector2(span.y,span.x).normalized()
	var result := ArrayMesh.new()
	for surface in source.get_surface_count():
		var arrays := source.surface_get_arrays(surface)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var tangents: PackedFloat32Array = arrays[Mesh.ARRAY_TANGENT] if surface != 2 else PackedFloat32Array()
		var rim_uv := PackedVector2Array()
		for i in vertices.size():
			var point := vertices[i]
			var upper := point.y > 0
			var cut := is_equal_approx(absf(point.y), FACE_Y)
			point.y = FACE_Y if upper else FACE_Y - thickness
			if not cut:
				point.y += -bevel if upper else bevel
			else:
				# Inset both cuts along the rounded contour, including the
				# duplicate vertices where the print and bevel meet.
				var xy := Vector2(point.x, point.z)
				var inside := Stock.FACE_SIZE * 0.5 - Vector2.ONE * Stock.CARD_RADIUS
				var radial := (xy - xy.clamp(-inside, inside)).normalized()
				xy -= radial * (bevel - Stock.CARD_BEVEL)
				point.x = xy.x
				point.z = xy.y
			if surface == 2: rim_uv.append(Vector2(point.x + point.z,(FACE_Y-point.y)/thickness))
			var slope := Vector2.ZERO
			if strength > 0.:
				var xy := Vector2(point.x,point.z)
				var inset := half - xy.abs()
				if maxf(inset.x,inset.y) < .21:
					var corner := int(xy.x>0.) + 2*int(xy.y>0.)
					var primary := corner == profile.y
					var amount := strength*(1. if primary else .13+.055*((profile.x+3*corner)%7))
					# Move the entire cut and shoulder inward together near
					# the diagonal. Keep the original UVs on the softened tip.
					var t := maxf(0.,1.-inset.x/.115)*maxf(0.,1.-inset.y/.115)
					xy -= xy.sign() * (.026*amount*t*t)
					point.x = xy.x
					point.z = xy.y
					if primary:
						# Deform both faces and the rim together so the thin
						# sheet stays continuous at the shoulder of the cut.
						var tip := maxf(0.,1.-(inset.x+inset.y)/.115)
						point.y += strength*.003*tip*tip
						slope = xy.sign()*strength*.006*tip/.115
						if folded:
							var distance_to_fold := maxf(0.,span.x*hinge.x-inset.dot(hinge))
							point.y += strength*.046*distance_to_fold
							slope += xy.sign()*hinge*strength*.046*smoothstep(0.,.009,distance_to_fold)
					# Clockwise profile order TL, TR, BR, BL. Move the entire
					# shoulder, including the underside, with a smooth tangent.
					var bend := bends[corner if corner < 2 else 5-corner]
					if bend > 0.:
						var flap := maxf(0.,1.-(inset.x+inset.y)/.15)
						point.y += .012*bend*flap*flap
						slope += xy.sign()*.16*bend*flap
			if lift != 0.0:
				var distance := axis.dot(Vector2(point.x,point.z))
				point.y += lift*distance*distance - minf(lift,0.)
				slope += 2.*lift*distance*axis
			if slope != Vector2.ZERO:
				var normal := normals[i]
				normals[i] = (normal - normal.y*Vector3(slope.x,0,slope.y)).normalized()
				if surface != 2:
					var tangent := Vector3(1,slope.x,0).normalized()*signf(normal.y)
					tangents[i*4] = tangent.x
					tangents[i*4+1] = tangent.y
			vertices[i] = point
		arrays[Mesh.ARRAY_VERTEX] = vertices
		arrays[Mesh.ARRAY_NORMAL] = normals
		if surface == 2: arrays[Mesh.ARRAY_TEX_UV] = rim_uv
		else: arrays[Mesh.ARRAY_TANGENT] = tangents
		result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return result
