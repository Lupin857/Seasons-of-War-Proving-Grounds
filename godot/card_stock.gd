extends RefCounted

const Linen = preload("res://linen_stock.gd")
const Shape = preload("res://card_shape.gd")
const FACE_SIZE := Shape.SIZE
const CARD_RADIUS := FACE_SIZE.x * Shape.CORNER_FRACTION
const CARD_THICKNESS := 0.026
const CARD_BEVEL := 0.0035

static var card_mesh: ArrayMesh
static var face_inks: Dictionary = {}
static var pile_inks: Dictionary = {}
static var phase_inks: Dictionary = {}
static var edge: StandardMaterial3D


static func source_art(card_name: String) -> Texture2D:
	if card_name.begins_with("res://") and ResourceLoader.exists(card_name): return load(card_name)
	var original: = card_name.get_slice(" → ", 0)
	var path: = "res://art/" + original + ".webp"
	if ResourceLoader.exists(path): return load(path)
	path = "res://art/printed/" + original + ".webp"
	if ResourceLoader.exists(path): return load(path)
	return preload("res://art/oasis-back.webp")

static func mesh() -> ArrayMesh:
	if card_mesh != null: return card_mesh
	var outline: Array[Vector2] = []
	var cut: Array[Vector2] = []
	var outward: Array[Vector2] = []
	var half := FACE_SIZE * .5
	var inside := half-Vector2.ONE*CARD_RADIUS
	var centers := [Vector2(inside.x,-inside.y),inside,Vector2(-inside.x,inside.y),-inside]
	for corner in 4:
		for step in 9:
			var angle := (corner-1 + step/8.0)*PI*.5
			var normal := Vector2.from_angle(angle)
			outward.append(normal)
			outline.append(centers[corner] + normal*CARD_RADIUS)
			cut.append(centers[corner] + normal*(CARD_RADIUS-CARD_BEVEL))
	card_mesh = ArrayMesh.new()
	for side in [1,-1]:
		var surface := SurfaceTool.new()
		surface.begin(Mesh.PRIMITIVE_TRIANGLES)
		for i in outline.size():
			var next := (i+1)%outline.size()
			var triangle := [Vector2.ZERO,cut[i],cut[next]] if side==1 else [Vector2.ZERO,cut[next],cut[i]]
			for point: Vector2 in triangle:
				surface.set_normal(Vector3.UP*side)
				surface.set_tangent(Plane(float(side),0,0,-1))
				surface.set_uv(Vector2(.5+point.x/FACE_SIZE.x*side,.5+point.y/FACE_SIZE.y))
				surface.add_vertex(Vector3(point.x,side*CARD_THICKNESS*.5,point.y))
		surface.index()
		surface.commit(card_mesh)
	var rim := SurfaceTool.new()
	rim.begin(Mesh.PRIMITIVE_TRIANGLES)
	var half_depth := CARD_THICKNESS*0.5
	var shoulder := half_depth-CARD_BEVEL
	for i in outline.size():
		var next := (i+1)%outline.size()
		for band in 3:
			# From the upper cut to the lower cut, with a straight center ply.
			for corner: Vector2i in [Vector2i(i,band),Vector2i(i,band+1),Vector2i(next,band+1),
					Vector2i(i,band),Vector2i(next,band+1),Vector2i(next,band)]:
				var layer := corner.y
				var rim_point := cut[corner.x] if layer in [0,3] else outline[corner.x]
				var y: float = [half_depth,shoulder,-shoulder,-half_depth][layer]
				var radial := outward[corner.x]
				var slope := 1.0 if band==0 else (-1.0 if band==2 else 0.0)
				rim.set_normal(Vector3(radial.x,slope,radial.y).normalized())
				rim.add_vertex(Vector3(rim_point.x,y,rim_point.y))
	rim.index()
	rim.commit(card_mesh)
	return card_mesh

# Pile cards use the same artwork and mesh with a surface that holds its
# colors as the card turns through the table light.
static func _face_ink(card_name: String, for_pile: bool) -> ShaderMaterial:
	var materials := pile_inks if for_pile else face_inks
	if materials.has(card_name): return materials[card_name]
	var ink := ShaderMaterial.new()
	ink.shader = preload("res://pile_card_print.gdshader") if for_pile else preload("res://card_print.gdshader")
	if for_pile: ink.render_priority = 1
	else: ink.set_shader_parameter("linen", Linen.normal_map())
	ink.set_shader_parameter("print_art", source_art(card_name))
	materials[card_name] = ink
	return ink

static func phase_material(original: ShaderMaterial) -> ShaderMaterial:
	if not phase_inks.has(original):
		var print := ShaderMaterial.new()
		print.shader = preload("res://phase_card_print.gdshader")
		print.set_shader_parameter("print_art",original.get_shader_parameter("print_art"))
		phase_inks[original] = print
	return phase_inks[original]


static func make(card_name: String, for_pile := false) -> MeshInstance3D:
	var card := MeshInstance3D.new()
	card.mesh = mesh()
	var back := _face_ink("oasis-back",for_pile)
	card.set_surface_override_material(0,_face_ink(card_name,for_pile))
	card.set_surface_override_material(1,back)
	if edge == null:
		edge = StandardMaterial3D.new()
		edge.albedo_color = Color("#514034")
		edge.roughness = 1.0
		edge.metallic_specular = 0.0
	card.set_surface_override_material(2,edge)
	return card
