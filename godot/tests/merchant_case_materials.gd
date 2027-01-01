extends RefCounted

# Only the importer fixture calls this. The case uses a shared origin and no
# authored UVs, so the shaders can follow the stock even as the tray travels.
const Brass = preload("res://map/brass.gd")
const Frame = preload("res://tests/merchant_case_frame.gdshader")
const Upholstery = preload("res://tests/merchant_case_lining.gdshader")
const Nap = preload("res://art/map/table/blue-mat-relief.png")

static func apply(holder: Node3D) -> void:
	var materials := {}
	for part: MeshInstance3D in holder.find_children("*","MeshInstance3D",true,false):
		var name_key := String(part.name).to_lower().replace(" ","").replace("_","")
		var main: Material = part.mesh.surface_get_material(0)
		var role := main.resource_name.to_lower() if main else ""
		if name_key.begins_with("fittedlining"): role = "felt"
		elif name_key.begins_with("archedkeeper"): role = "leather"
		elif name_key.begins_with("pressedborder"): role = "impression"
		elif name_key.begins_with("recessedfrieze"): role = "engraved"
		if not materials.has(role):
			materials[role] = _finish(role)
		part.material_override = materials[role]

static func _finish(role: String) -> ShaderMaterial:
	if role in ["felt","leather","impression"]:
		var lining := ShaderMaterial.new()
		lining.shader = Upholstery
		lining.set_shader_parameter("nap",Nap)
		lining.set_shader_parameter("kind",["felt","leather","impression"].find(role))
		return lining
	var metal := Brass.finish(Frame)
	metal.set_shader_parameter("polish",{"bright":1.0,"trim":.74,"rail":.46,"engraved":.36,"dark":.03,"body":.0}.get(role,.5))
	metal.set_shader_parameter("engraved",role=="engraved")
	return metal
