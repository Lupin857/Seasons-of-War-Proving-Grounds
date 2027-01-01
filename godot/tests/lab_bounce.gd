extends RefCounted

# Test-only approximation for the frozen, two-sided scroll in lighting C.
# The cylinder hides the first radius of the receiving plane from overhead.
# Extend the indirect-light falloff past that radius on both visible sides.
const COMMON := """
uniform vec3 lab_center;
uniform vec3 lab_shape; // half separation, outer radius, half axial length
float coil_cover(vec2 pos) {
	vec2 gap = abs(pos) - lab_shape.xz;
	float d = length(vec2(gap.x,max(0.,gap.y))) / lab_shape.y;
	return (1.-smoothstep(.48,2.95,d)) / (1.+.52*pow(max(d-.75,0.),2.));
}
"""

const PAPER := """
	// Keep the actual curled silhouette and travelling fold. Replace part of
	// the high-frequency slope with the lower-frequency unprinted relief.
	vec2 broad_slope = textureLod(relief_map,p,2.).rg*2.-1.;
	vec3 fold_normal = normalize(lab_geometric + relief_strength*.76*
		(broad_slope.x*TANGENT+broad_slope.y*BINORMAL));
	NORMAL = normalize(mix(fold_normal,NORMAL,.42));
	vec3 relative = (INV_VIEW_MATRIX*vec4(VERTEX,1.)).xyz-lab_center;
	float visible_plane = smoothstep(0.,.15,laid_length()-abs(UV.x-.5)*span.x);
	float cover = coil_cover(relative.xz)*visible_plane;
	AO = 1.-.87*cover;
	// C uses two unshadowed directional lights for some of its indirect fill.
	AO_LIGHT_AFFECT = .45;
	// Return a little warm diffuse light to the inward-facing roll walls.
	vec3 wall = mat3(INV_VIEW_MATRIX)*NORMAL;
	float inward = max(0.,-sign(relative.x)*wall.x);
	float view_factor = inward*(1.-visible_plane)*smoothstep(.05,.95,relative.y/lab_shape.y);
	EMISSION = ALBEDO*vec3(.074,.052,.029)*view_factor;
"""

const WOOD := """
	vec3 relative = (INV_VIEW_MATRIX*vec4(VERTEX,1.)).xyz-lab_center;
	float cover = coil_cover(relative.xz);
	AO = 1.-.86*cover;
	AO_LIGHT_AFFECT = .39;
	// Broad canopy reflection on the satin finish. The engine applies the
	// dielectric BRDF and ambient occlusion to the incoming sky radiance.
	vec3 reflected = mat3(INV_VIEW_MATRIX)*reflect(-VIEW,NORMAL);
	float width = .32+.65*ROUGHNESS;
	float angle_loss = max(0.,1.-dot(reflected,normalize(vec3(-.38,.90,-.18))));
	float skylight = exp(-angle_loss/(width*width));
	SPECULAR = mix(SPECULAR,.40,.72);
	RADIANCE = vec4(vec3(1.,.94,.87)*(.115+.215*skylight)*(1.-.55*cover),.94);
"""

static func _probe(source: ShaderMaterial, code: String, center: Vector3, shape: Vector3) -> ShaderMaterial:
	var mat: ShaderMaterial = source.duplicate()
	var shader := Shader.new()
	var src := source.shader.code
	if not src.contains("void fragment() {") or not src.contains("RIM_TINT = .72;"): return null
	shader.code = src.replace("void fragment() {", COMMON + "\nvoid fragment() { vec3 lab_geometric = NORMAL;").replace(
		"RIM_TINT = .72;",code+"\n	RIM_TINT = .72;")
	mat.shader = shader
	for param in source.shader.get_shader_uniform_list():
		var value = source.get_shader_parameter(param.name)
		if value != null: mat.set_shader_parameter(param.name,value)
	mat.set_shader_parameter("lab_center",center)
	mat.set_shader_parameter("lab_shape",shape)
	return mat

static func apply(screen) -> bool:
	var roll = screen.opening.roll
	var paper: MeshInstance3D
	var wood: MeshInstance3D
	for entry in roll.planes:
		if entry.paper and entry.mode == 1 and entry.mat.shader == roll.Roll:
			paper = entry.node
	var walnut: ShaderMaterial = screen.tabletop.layers[screen.tabletop.materials.wood]
	for node in screen.board.root.get_children():
		if node is MeshInstance3D and node.material_override == walnut:
			wood = node
			break
	if not paper or not wood: return false
	var mat: ShaderMaterial = paper.material_override
	var span: Vector2 = mat.get_shader_parameter("span")
	var phase: float = mat.get_shader_parameter("unroll_phase")
	var curl: float = mat.get_shader_parameter("curl")
	# Match the outer turn of opening_spool.gdshaderinc.
	var front := span.x*.5*lerpf(.058,1.,smoothstep(0.,.89,phase))
	var core := .14*(.72+.28*curl)
	var radius := sqrt(core*core+2.*.007*(.58+.42*curl)*(span.x*.5-front))
	var shape := Vector3(front,radius,span.y*.48)
	var center := paper.global_position
	var paper_probe := _probe(mat,PAPER,center,shape)
	var wood_probe := _probe(walnut,WOOD,center,shape)
	if not paper_probe or not wood_probe: return false
	paper.material_override = paper_probe
	wood.material_override = wood_probe
	screen.table.sun.shadow_opacity = .95
	screen.table.sun.light_angular_distance = 1.15
	return true
