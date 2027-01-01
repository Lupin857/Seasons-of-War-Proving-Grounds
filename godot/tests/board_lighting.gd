extends RefCounted

# Frozen full-board study, in order: C, then revised. Only the private test
# scene is modified. Use the original layer references when finding the art.
const Rig = preload("res://tests/lab_rig.gd")
const PAPER := """
	vec2 broad = textureLod(relief_map,p,2.).rg*2.-1.;
	vec3 fold = normalize(board_normal + relief_strength*.76*
		(broad.x*TANGENT + broad.y*BINORMAL));
	NORMAL = normalize(mix(fold,NORMAL,.42));
"""
const WOOD := """
	vec3 reflected = mat3(INV_VIEW_MATRIX)*reflect(-VIEW,NORMAL);
	float width = .32+.65*ROUGHNESS;
	float angle_loss = max(0.,1.-dot(reflected,normalize(vec3(-.38,.90,-.18))));
	float skylight = exp(-angle_loss/(width*width));
	SPECULAR = mix(SPECULAR,.40,.72);
	RADIANCE = vec4(vec3(1.,.94,.87)*(.115+.215*skylight),.94);
"""

static func _material(source: ShaderMaterial, code: String) -> ShaderMaterial:
	var mat: ShaderMaterial = source.duplicate()
	var shader := Shader.new()
	shader.code = code
	mat.shader = shader
	for param in source.shader.get_shader_uniform_list():
		var value = source.get_shader_parameter(param.name)
		if value != null: mat.set_shader_parameter(param.name,value)
	return mat

static func _finish(source: ShaderMaterial, body: String) -> ShaderMaterial:
	var code := source.shader.code
	if not code.contains("void fragment() {") or not code.contains("RIM_TINT = .72;"): return null
	code = code.replace("void fragment() {","void fragment() { vec3 board_normal = NORMAL;")
	return _material(source,code.replace("RIM_TINT = .72;",body+"\n RIM_TINT = .72;"))

static func _contact(source: ShaderMaterial) -> ShaderMaterial:
	# The sun already projects the torn edge and tassels. Only attenuate
	# the indirect fill immediately underneath material near the receiver.
	var code := source.shader.code
	if code.contains("Only attenuate adjacent fill"): return source
	if not code.contains("vec2 offset = p - direction * altitude;"): return null
	return _material(source,code.get_slice("vec2 offset = p - direction * altitude;",0)+"""
		float nearby = 0.;
		for (int i=0; i<12; i++) {
			nearby += coverage(p + SHADOW_TAPS[i]*(paper ? .009 : .013));
		}
		ALBEDO = vec3(.005,.003,.001);
		ALPHA = shadow_strength*(paper ? .23 : .34)*(nearby/12.)*
			(1.-smoothstep(.025,.09,altitude));
	}
	""")

static func apply_mode(screen,mode:int) -> bool:
	if mode < 0 or mode > 1: return false
	var tuning = screen.hover_preview.tuning
	var saved: Dictionary = tuning.lighting
	tuning.lighting = saved.merged(Rig.SIDE,true)
	screen.lighting.apply(screen)
	tuning.lighting = saved
	var sun: DirectionalLight3D = screen.table.sun
	if not sun.shadow_enabled: return false
	var top = screen.tabletop
	var paper: ShaderMaterial = top.layers[top.sheet.get_texture()]
	var walnut: ShaderMaterial = top.layers[top.materials.wood]
	var layers: Array = top.layers.values()
	var projections: Array = top.shadows.values()
	var seen := 0
	for node in screen.board.root.get_children():
		if not node is MeshInstance3D or not node.mesh is PlaneMesh: continue
		var mat = node.material_override
		if mat in projections:
			if mode == 0:
				if mat.get_shader_parameter("paper"): node.visible = false
			else:
				node.material_override = _contact(mat)
				if not node.material_override: return false
				node.visible = true
		elif mat in layers:
			seen += 1
			if mat == paper or (mode == 1 and mat != walnut):
				node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED
			if mode == 1 and mat in [paper,walnut]:
				node.material_override = _finish(mat,PAPER if mat == paper else WOOD)
				if not node.material_override: return false
	if mode == 1:
		# Retain some fill for legibility under tall objects, below the
		# .95 cast opacity used by the earlier moving roll experiment.
		sun.shadow_opacity = .82
		sun.light_angular_distance = 1.4
		# The shallow key grazes the double-sided surface. Keep the
		# receiver clear of its own sampled shadow at this camera scale.
		sun.shadow_normal_bias = maxf(sun.shadow_normal_bias,1.5)
		RenderingServer.global_shader_parameter_set("oasis_contact",Vector4(1.05,.83,.72,1.))
	print("BOARD LIGHT ",mode," layers ",seen," opacity ",sun.shadow_opacity)
	return seen >= 4
