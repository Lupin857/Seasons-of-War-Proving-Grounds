extends RefCounted
## A shared, double-struck coin. Units are fractions of the bowl diameter.
const Brass = preload("res://map/brass.gd")
const RADIUS := .102
const HALF_HEIGHT := .022
const STEPS := 64
const PROFILE := [
	Vector2(.089,-HALF_HEIGHT), Vector2(.096,-HALF_HEIGHT), Vector2(.100,-.020),
	Vector2(RADIUS,-.016), Vector2(RADIUS,.016),
	Vector2(.100,.020), Vector2(.096,HALF_HEIGHT), Vector2(.089,HALF_HEIGHT)
]
# Mean perimeter sampled at 64 angles in the original coin photograph.
const EDGE := [
	0.988,0.989,0.986,0.98,0.977,0.978,0.98,0.977,
	0.978,0.973,0.983,0.972,0.978,0.98,0.975,0.969,
	0.97,0.975,0.976,0.978,0.987,0.98,0.975,0.968,
	0.963,0.964,0.963,0.965,0.972,0.978,0.98,0.983,
	0.985,0.985,0.98,0.984,0.985,0.984,0.973,0.97,
	0.964,0.959,0.956,0.959,0.963,0.972,0.982,0.99,
	0.993,0.991,0.991,0.999,0.995,0.988,0.985,0.983,
	0.982,0.98,0.98,0.985,0.991,0.991,0.992,0.991,
]
static var _mesh: ArrayMesh

static func make(index: int = 0) -> MeshInstance3D:
	if not _mesh:
		_mesh = _mint()
	var coin := MeshInstance3D.new()
	coin.layers |= preload("res://map/cursor_lamp.gd").BRASS
	coin.mesh = _mesh
	coin.set_instance_shader_parameter("wear_seed", float(index % 31))
	return coin

static func _mint() -> ArrayMesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for row in PROFILE.size():
		var p: Vector2 = PROFILE[row]
		var before: Vector2 = PROFILE[maxi(row-1,0)]
		var after: Vector2 = PROFILE[mini(row+1,PROFILE.size()-1)]
		var slope := ((p-before).normalized()+(after-p).normalized()).normalized()
		for i in STEPS:
			var d := Vector2.from_angle(TAU*i/STEPS)
			var point := d*p.x*float(EDGE[i])
			surface.set_normal(Vector3(d.x*slope.y,-slope.x,d.y*slope.y))
			surface.set_uv(point/(2.0*RADIUS))
			surface.add_vertex(Vector3(point.x,p.y,point.y))
			if row == 0: continue
			var a := (row-1)*STEPS+i
			var b := (row-1)*STEPS+(i+1)%STEPS
			for j in [a,b,a+STEPS,b,b+STEPS,a+STEPS]:
				surface.add_index(j)
	var top := (PROFILE.size()-1)*STEPS
	for i in range(1,STEPS-1):
		for j in [0,i+1,i,top,top+i,top+i+1]:
			surface.add_index(j)
	var material := Brass.finish(preload("res://map/water_coin.gdshader"))
	material.set_shader_parameter("wave_mask",preload("res://art/map/table/water-waves.png"))
	material.set_shader_parameter("wave_relief",preload("res://art/map/table/water-relief.png"))
	material.set_shader_parameter("coin_art",preload("res://art/map/table/water-face.png"))
	surface.set_material(material)
	return surface.commit()
