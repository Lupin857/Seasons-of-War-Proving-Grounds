extends RefCounted

const COLOR = preload("res://art/map/table/brass.png")
const DETAIL = preload("res://art/map/table/brass-detail.png")

static func finish(shader: Shader) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = shader
	material.set_shader_parameter("brass", COLOR)
	material.set_shader_parameter("tent_room",preload("res://map/brass_room.res"))
	material.set_shader_parameter("brass_detail", DETAIL)
	return material

# Both turned props share the bowl's maps, but not its coin-contact uniforms.
static func planished(shader: Shader) -> ShaderMaterial:
	var material := finish(shader)
	material.set_shader_parameter("brass",preload("res://art/map/table/bowl-albedo.png"))
	material.set_shader_parameter("brass_detail",preload("res://art/map/table/bowl-normal.png"))
	material.set_shader_parameter("satin_map",preload("res://art/map/table/bowl-roughness.png"))
	material.set_shader_parameter("alloy_map",preload("res://art/map/table/bowl-metallic.png"))
	return material

static func hardware(tint: Color, roughness: float, texture_weight := 0.18) -> ShaderMaterial:
	var material := finish(preload("res://map/brass_hardware.gdshader"))
	material.set_shader_parameter("tint", tint)
	material.set_shader_parameter("satin", roughness)
	material.set_shader_parameter("texture_weight", texture_weight)
	return material
