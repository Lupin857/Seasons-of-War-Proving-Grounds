extends RefCounted

# Keep the shared print plane, UVs and rounded silhouette. Extra stock extends
# down so Table's ray tests and hover projection still meet the printed face.
const Stock = preload("res://card_stock.gd")
const CARD_THICKNESS := 0.036
const FIELD_THICKNESS := 0.052
const FACE_Y := Stock.CARD_THICKNESS * 0.5
const EDGE = preload("res://map/pressed_edge.gdshader")

static var meshes := {}
static var edges := {}

static func apply(card: MeshInstance3D, field: bool) -> void:
	if not meshes.has(field):
		var thickness := FIELD_THICKNESS if field else CARD_THICKNESS
		meshes[field] = _stock_mesh(thickness, 0.001 if field else 0.006)
		var edge := ShaderMaterial.new()
		edge.shader = EDGE
		edge.set_shader_parameter("face_y", FACE_Y)
		edge.set_shader_parameter("thickness", thickness)
		edge.set_shader_parameter("board", field)
		edges[field] = edge
	card.mesh = meshes[field]
	card.set_surface_override_material(2, edges[field])

static func _stock_mesh(thickness: float, bevel: float) -> ArrayMesh:
	var source := Stock.mesh()
	var result := ArrayMesh.new()
	for surface in source.get_surface_count():
		var arrays := source.surface_get_arrays(surface)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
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
			vertices[i] = point
		arrays[Mesh.ARRAY_VERTEX] = vertices
		result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return result
