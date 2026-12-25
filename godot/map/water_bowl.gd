extends RefCounted
## Reusable tabletop prop. The caller owns the exact count and the display label.
## All measurements are relative to the outer diameter, with +Y up.
const BOWL := [
	Vector2(.24,0), Vector2(.265,.003), Vector2(.28,.01),
	Vector2(.28,.02), Vector2(.273,.028), Vector2(.29,.033),
	Vector2(.346,.042), Vector2(.38,.053), Vector2(.409,.077),
	Vector2(.435,.115), Vector2(.458,.171), Vector2(.47,.196),
	Vector2(.483,.199), Vector2(.49,.203), Vector2(.497,.211),
	Vector2(.500,.220), Vector2(.498,.230), Vector2(.489,.236),
	Vector2(.478,.238), Vector2(.468,.235), Vector2(.462,.228),
	Vector2(.459,.218), Vector2(.449,.215), Vector2(.439,.214),
	Vector2(.433,.217), Vector2(.426,.216), Vector2(.421,.21),
	Vector2(.418,.197), Vector2(.409,.157), Vector2(.388,.112),
	Vector2(.37,.084), Vector2(.359,.073), Vector2(.348,.068),
	Vector2(.33,.067), Vector2(.28,.067)
]
const GEM := [
	Vector2(.078,0), Vector2(.091,.002), Vector2(.10,.01),
	Vector2(.102,.026), Vector2(.098,.035), Vector2(.085,.044),
	Vector2(.077,.045), Vector2(.074,.043), Vector2(.071,.043),
	Vector2(.067,.046), Vector2(.058,.047)
]
const LAYER := [Vector2(-.153,-.16), Vector2(.212,-.05), Vector2(-.060,.211),
	Vector2(0,0), Vector2(-.212,.05), Vector2(.153,.16), Vector2(.060,-.211)]
const MAX_SHOWN := 28
static var _bowl: ArrayMesh
static var _token: ArrayMesh
static var _shadow: PlaneMesh

static func make(diameter: float, count: int) -> Node3D:
	assert(diameter > 0.0)
	if not _bowl:
		_bowl = _lathe(BOWL, 96)
		var metal := ShaderMaterial.new()
		metal.shader = preload("res://map/bowl_brass.gdshader")
		metal.set_shader_parameter("brass", preload("res://art/map/table/brass.png"))
		metal.set_shader_parameter("slots", PackedVector2Array(LAYER))
		_bowl.surface_set_material(0, metal)
		_token = _lathe(GEM, 48)
		var water := ShaderMaterial.new()
		water.shader = preload("res://map/water_glass.gdshader")
		_token.surface_set_material(0, water)
		_shadow = PlaneMesh.new()
		_shadow.size = Vector2.ONE * 1.5
		var contact := ShaderMaterial.new()
		contact.shader = preload("res://map/bowl_contact.gdshader")
		_shadow.material = contact
	var bowl := MeshInstance3D.new()
	bowl.mesh = _bowl
	var brass: ShaderMaterial = _bowl.surface_get_material(0).duplicate()
	brass.set_shader_parameter("occupied", clampi(count, 0, LAYER.size()))
	bowl.material_override = brass
	bowl.name = "WaterBowl"
	bowl.scale = Vector3.ONE * diameter
	var shade := MeshInstance3D.new()
	shade.name = "ContactShadow"
	shade.mesh = _shadow
	shade.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	shade.position.y = .003
	bowl.add_child(shade)
	# The physical bowl holds four layers. Extra water stays in the numerical counter.
	for i in mini(count, MAX_SHOWN):
		var layer := floori(float(i) / LAYER.size())
		var at: Vector2 = LAYER[i % LAYER.size()].rotated(layer * .42)
		var token := MeshInstance3D.new()
		token.mesh = _token
		token.name = "Water%d" % (i+1)
		token.position = Vector3(at.x, .0675 + layer * .047, at.y)
		token.rotation.y = sin(i * 4.1 + .3) * .55
		token.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		bowl.add_child(token)
	return bowl

# Rotate an ordered radial cross section around Y. Profile endpoints are
# horizontal so the closed top and bottom meet their sidewalls smoothly.
static func _lathe(profile: Array, steps: int) -> ArrayMesh:
	var mesh := SurfaceTool.new()
	mesh.begin(Mesh.PRIMITIVE_TRIANGLES)
	for row in profile.size():
		var p: Vector2 = profile[row]
		var before: Vector2 = profile[maxi(row - 1, 0)]
		var after: Vector2 = profile[mini(row + 1, profile.size() - 1)]
		var slope := ((p - before).normalized() + (after - p).normalized()).normalized()
		for i in steps:
			var d := Vector2.from_angle(TAU * i / steps)
			mesh.set_normal(Vector3(d.x * slope.y, -slope.x, d.y * slope.y))
			mesh.set_uv(d * p.x)
			mesh.add_vertex(Vector3(d.x * p.x, p.y, d.y * p.x))
			if row == 0: continue
			var a := (row-1) * steps + i
			var b := (row-1) * steps + (i+1) % steps
			for index in [a,b,a+steps,b,b+steps,a+steps]:
				mesh.add_index(index)
	var top := (profile.size()-1)*steps
	for i in range(1, steps-1):
		for index in [0,i+1,i,top,top+i,top+i+1]:
			mesh.add_index(index)
	return mesh.commit()
