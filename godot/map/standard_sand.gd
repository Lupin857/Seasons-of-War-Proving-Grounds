extends RefCounted

const Cloud = preload("res://map/battle_sand_cloud.gd")
const Standard = preload("res://map/army_standard.gd")
const METAL_COUNT := 1024
static var metal_points: ImageTexture
var holder: MeshInstance3D
var fabric: MeshInstance3D
var cloud: Cloud
var complete := false

# The brass mesh is shared. Sample its triangles once, by area so the
# many tiny decorative bevels don't take all the grains from the shaft.
static func _sample_metal(mesh: Mesh) -> ImageTexture:
	var points := mesh.get_faces()
	var cumulative := PackedFloat64Array()
	var area := 0.0
	for i in range(0,points.size(),3):
		area += (points[i+1]-points[i]).cross(points[i+2]-points[i]).length()
		cumulative.append(area)
	var random := RandomNumberGenerator.new()
	random.seed = 45973
	var data := Image.create(METAL_COUNT,1,false,Image.FORMAT_RGBAF)
	for i in METAL_COUNT:
		var start := cumulative.bsearch(random.randf()*area)*3
		var u := sqrt(random.randf())
		var p := points[start].lerp(points[start+1].lerp(points[start+2],random.randf()),u)
		data.set_pixel(i,0,Color(p.x,p.y,p.z))
	return ImageTexture.create_from_image(data)

func begin(screen, old: Standard, parent: Node3D, seconds: float) -> void:
	holder = old.holder
	fabric = holder.get_node("Swallowtail")
	old.tree_exiting.connect(cancel,CONNECT_ONE_SHOT)
	var cfg: Dictionary = old.cfg
	var settings: Dictionary = old.tuning.timings
	var linger: float = cfg.standard_linger_ms*0.001
	if settings.density <= 0 or linger <= 0 or seconds <= 0: return
	if not metal_points: metal_points = _sample_metal(holder.mesh)
	var ink := ShaderMaterial.new()
	ink.shader = preload("res://map/standard_particles.gdshader")
	ink.set_shader_parameter("metal_points",metal_points)
	ink.set_shader_parameter("panel",old.cloth.get_shader_parameter("panel"))
	ink.set_shader_parameter("hang",Standard.HANG)
	ink.set_shader_parameter("weave",old.cloth.get_shader_parameter("weave"))
	ink.set_shader_parameter("seconds",seconds)
	ink.set_shader_parameter("lifetime_max",linger)
	ink.set_shader_parameter("pitch",cfg.standard_grain_size*0.018)
	ink.set_shader_parameter("spread",cfg.standard_spread)
	ink.set_shader_parameter("wind",settings.wind)
	ink.set_shader_parameter("turbulence",settings.turbulence)
	ink.set_shader_parameter("color_time",settings.gold_time*0.001)
	cloud = Cloud.new()
	cloud.emitting = false
	cloud.amount = clampi(roundi(850*settings.density),1,METAL_COUNT*2)
	cloud.lifetime = seconds+linger+0.12
	cloud.visibility_aabb = AABB(Vector3.ONE*-5.,Vector3.ONE*10.)
	cloud.process_material = ink
	parent.add_child(cloud)
	cloud.global_position = holder.to_global(Vector3.UP*0.775)
	sample(0.0)
	cloud.configure(screen,1.55*holder.global_basis.y.length(),Vector2(.45,-.89),Vector2(7.,19.),1.)

func sample(progress: float) -> void:
	if complete or not is_instance_valid(holder): return
	holder.set_instance_shader_parameter("sand_loss",progress)
	fabric.set_instance_shader_parameter("sand_loss",progress)
	complete = progress >= 1.0
	if not is_instance_valid(cloud): return
	# Follow the falling hardware until release. The detached cloud stays
	# in the board frame even as the incoming standard takes its place.
	var ink := cloud.process_material as ShaderMaterial
	ink.set_shader_parameter("source_pose",cloud.global_transform.affine_inverse()*holder.global_transform)
	ink.set_shader_parameter("progress",progress)

func cancel() -> void:
	if complete: return
	if is_instance_valid(cloud):
		cloud.hide()
		cloud.queue_free()
	if is_instance_valid(holder): holder.set_instance_shader_parameter("sand_loss",0.)
	if is_instance_valid(fabric): fabric.set_instance_shader_parameter("sand_loss",0.)
