extends RefCounted
## A single closed brass shell. The root sits on the supporting surface.
## Dimensions are world units, measured over the outermost part of the roll.

const Brass = preload("res://map/brass.gd")
const BRASS = Brass.COLOR
const ENGRAVING = preload("res://art/map/table/tray-reference.png")
const MATERIAL = preload("res://map/merchant_brass.gdshader")
const RADIUS := 0.36
const FLOOR_Y := 0.045
const CORNER_STEPS := 12

# Cross-section from the underside, over the rolled bead, down to the well.
# x is distance inward from the outer edge, y is height above the table.
const PROFILE := [
	Vector2(0.185, 0.0), Vector2(0.134, 0.0), Vector2(0.108, 0.008),
	Vector2(0.090, 0.026), Vector2(0.041, 0.105), Vector2(0.012, 0.131),
	Vector2(0.000, 0.155), Vector2(0.001, 0.178), Vector2(0.013, 0.201),
	Vector2(0.034, 0.215), Vector2(0.061, 0.220), Vector2(0.091, 0.218),
	Vector2(0.114, 0.207), Vector2(0.130, 0.188), Vector2(0.139, 0.165),
	Vector2(0.161, 0.107), Vector2(0.186, 0.073), Vector2(0.209, 0.056),
	Vector2(0.231, 0.050), Vector2(0.250, 0.055), Vector2(0.263, 0.055),
	Vector2(0.279, FLOOR_Y), Vector2(0.315, FLOOR_Y)
]

static func unit_scale(width: float, depth: float) -> float:
	return minf(width / 10.0, depth / 4.8)

static var _last_shell: ArrayMesh
static var _last_size: Vector2

static func make(width: float, depth: float) -> Node3D:
	assert(width > 0 and depth > 0)
	var tray := MeshInstance3D.new()
	tray.layers |= preload("res://map/cursor_lamp.gd").BRASS
	tray.name = "MerchantTray"
	var unit := unit_scale(width, depth)
	var dimensions := Vector2(width, depth) / unit
	# Only share immutable geometry. Each tray retains its own brass settings.
	if _last_shell == null or _last_size != Vector2(width, depth):
		_last_shell = _shell(dimensions, unit)
		_last_size = Vector2(width, depth)
	tray.mesh = _last_shell
	var brass := Brass.finish(MATERIAL)
	brass.set_shader_parameter("engraving", ENGRAVING)
	brass.set_shader_parameter("dimensions", dimensions)
	tray.material_override = brass
	return tray

static func _shell(dimensions: Vector2, unit: float) -> ArrayMesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var half_size := dimensions * 0.5
	var arc := half_size - Vector2.ONE * RADIUS
	var ring := (CORNER_STEPS + 1) * 4
	for layer in PROFILE.size():
		var section: Vector2 = PROFILE[layer]
		var before: Vector2 = PROFILE[maxi(0, layer - 1)]
		var after: Vector2 = PROFILE[mini(PROFILE.size() - 1, layer + 1)]
		var slope := ((section - before).normalized() + (after - section).normalized()).normalized()
		for corner in 4:
			var center := arc * Vector2(1 if corner < 2 else -1, 1 if corner in [1, 2] else -1)
			for step in CORNER_STEPS + 1:
				var angle := (corner - 1 + float(step) / CORNER_STEPS) * PI * 0.5
				var radial := Vector2.from_angle(angle)
				var point := center + radial * (RADIUS - section.x)
				surface.set_normal(Vector3(radial.x * slope.y, slope.x, radial.y * slope.y))
				surface.set_uv(point)
				surface.set_uv2(section)
				surface.add_vertex(Vector3(point.x, section.y, point.y) * unit)
		if layer == 0: continue
		for i in ring:
			var a := (layer - 1) * ring + i
			var b := (layer - 1) * ring + (i + 1) % ring
			for index in [a, b, a + ring, b, b + ring, a + ring]:
				surface.add_index(index)
	# Both flat caps share the level end normals of the sweep.
	var top := (PROFILE.size() - 1) * ring
	for i in range(1, ring - 1):
		for index in [0, i + 1, i, top, top + i, top + i + 1]:
			surface.add_index(index)
	return surface.commit()
