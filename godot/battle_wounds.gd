extends TextureRect

# A transparent, orthographic 3D surface rides its card's Control. Cubes are
# positioned in screen pixels, so they stay put through a charge or a crop.
static var block_mesh: ArrayMesh
static var block_material: ShaderMaterial
static var shadow_mesh: QuadMesh
static var shadow_material: ShaderMaterial

var surface := SubViewport.new()
var camera := Camera3D.new()
var cubes: Array[Dictionary] = []
var unit_id := 0
var face_size := Vector2.ZERO
var side := 1.0
var count := 0
var clock := 0.0
var rate := 1.0
var target_global := Vector2.INF
var animated := false

func _assets() -> void:
	if block_mesh: return
	block_mesh=_beveled_cube()
	block_material=ShaderMaterial.new()
	block_material.shader=Shader.new()
	block_material.shader.code="""
shader_type spatial;
render_mode unshaded;
uniform sampler2D wood : filter_linear_mipmap, repeat_disable;
varying vec3 grain_pos;
varying vec3 grain_normal;
varying vec3 light_normal;
void vertex() {
	grain_pos=VERTEX;
	grain_normal=NORMAL;
	light_normal=normalize(MODEL_NORMAL_MATRIX*NORMAL);
}
void fragment() {
	vec3 n=abs(grain_normal);
	float face;
	vec2 grain_uv;
	if(n.x>=n.y && n.x>=n.z){
		face=grain_normal.x>0.0 ? 0.0 : 1.0;
		grain_uv=grain_pos.zy;
	}else if(n.y>=n.z){
		face=grain_normal.y>0.0 ? 2.0 : 3.0;
		grain_uv=grain_pos.xz;
	}else{
		face=grain_normal.z>0.0 ? 4.0 : 5.0;
		grain_uv=grain_pos.xy;
	}
	vec2 origin=vec2(mod(face,3.0),floor(face/3.0));
	vec3 sample_wood=texture(wood,(origin+clamp(grain_uv+.5,0.005,.995))/vec2(3.0,2.0)).rgb;
	vec3 dye=face==1.0 || face==5.0 ? vec3(.75,.21,.13) : vec3(.72,.18,.115);
	float diffuse=max(0.0,dot(normalize(light_normal),normalize(vec3(-.48,.69,.61))));
	ALBEDO=dye*sample_wood.r*(.63+.76*diffuse+.07*(sample_wood.g-.5))+.025*(1.0-sample_wood.b)*pow(diffuse,8.0);
}
"""
	block_material.set_shader_parameter("wood",load("res://art/wound-wood.webp"))
	shadow_mesh=QuadMesh.new()
	shadow_mesh.size=Vector2.ONE
	shadow_material=ShaderMaterial.new()
	shadow_material.shader=Shader.new()
	shadow_material.shader.code="""
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;
uniform float strength=.55;
void fragment() {
	float blur=1.0-smoothstep(.14,.50,length(UV-vec2(.5)));
	ALBEDO=vec3(.07,.035,.014);
	ALPHA=strength*blur;
}
"""

static func _polygon(surface:SurfaceTool, vertices:Array, normal:Vector3) -> void:
	for i in range(1,vertices.size()-1):
		var a:Vector3=vertices[0]
		var b:Vector3=vertices[i]
		var c:Vector3=vertices[i+1]
		var tri:=[a,c,b] if (b-a).cross(c-a).dot(normal)>0 else [a,b,c]
		for point in tri:
			surface.set_normal(normal)
			surface.add_vertex(point)

static func _beveled_cube() -> ArrayMesh:
	var surface:=SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var inner:=.45
	var axes:=[Vector3.RIGHT,Vector3.UP,Vector3.BACK]
	for axis in 3:
		var a:Vector3=axes[axis]
		var b:Vector3=axes[(axis+1)%3]
		var c:Vector3=axes[(axis+2)%3]
		for sign_a:float in [-1,1]:
			var center:=a*.5*sign_a
			_polygon(surface,[center-b*inner-c*inner,center+b*inner-c*inner,center+b*inner+c*inner,center-b*inner+c*inner],a*sign_a)
			for sign_b:float in [-1,1]:
				var edge_a:=center+b*inner*sign_b
				var edge_b:=a*inner*sign_a+b*.5*sign_b
				_polygon(surface,[edge_a-c*inner,edge_a+c*inner,edge_b+c*inner,edge_b-c*inner],(a*sign_a+b*sign_b).normalized())
	for x:float in [-1,1]:
		for y:float in [-1,1]:
			for z:float in [-1,1]:
				var corner:=Vector3(x,y,z)
				_polygon(surface,[corner*Vector3(.5,inner,inner),corner*Vector3(inner,.5,inner),corner*Vector3(inner,inner,.5)],corner.normalized())
	surface.index()
	return surface.commit()

func setup(uid: int, footprint: Vector2, wounds: int) -> void:
	_assets()
	unit_id=uid
	face_size=footprint
	side=clampf(footprint.x*.12,5.0,18.0)
	var overhead:=ceilf(side*6)
	position=Vector2(-side,-overhead)
	size=Vector2(footprint.x+side*2,footprint.y+overhead+side)
	mouse_filter=Control.MOUSE_FILTER_IGNORE
	expand_mode=TextureRect.EXPAND_IGNORE_SIZE
	stretch_mode=TextureRect.STRETCH_SCALE
	surface.size=Vector2i(size.ceil())
	surface.own_world_3d=true
	surface.transparent_bg=true
	surface.handle_input_locally=false
	surface.gui_disable_input=true
	surface.msaa_3d=Viewport.MSAA_2X
	add_child(surface)
	camera.projection=Camera3D.PROJECTION_ORTHOGONAL
	camera.keep_aspect=Camera3D.KEEP_HEIGHT
	camera.size=surface.size.y
	camera.position=Vector3(surface.size.x*.5,-surface.size.y*.5,256)
	camera.far=512
	surface.add_child(camera)
	texture=surface.get_texture()
	set_counts(wounds,wounds,0,1.0)

func _add_cube(index: int) -> Dictionary:
	var cube:=MeshInstance3D.new()
	cube.mesh=block_mesh
	cube.material_override=block_material
	cube.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	surface.add_child(cube)
	var shadow:=MeshInstance3D.new()
	shadow.mesh=shadow_mesh
	shadow.material_override=shadow_material.duplicate()
	shadow.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	surface.add_child(shadow)
	var rng:=RandomNumberGenerator.new()
	rng.seed=(unit_id+31)*4903+index*139
	return {"mesh":cube,"shadow":shadow,"yaw":rng.randf_range(-PI,PI),
		"roll":rng.randf_range(-1.1,1.1),"pitch":rng.randf_range(-.9,.9),"jitter":Vector2(rng.randf_range(-.10,.10),rng.randf_range(-.10,.10)),
		"time":0.0,"kind":0,"height":0.0,"delay":0.0}

func set_counts(before: int, after: int, start_delay: float, speed: float, settled_global:=Vector2.INF) -> void:
	count=maxi(0,after)
	rate=speed
	clock=0
	target_global=settled_global
	var total:=maxi(before,count)
	while cubes.size()>total:
		var old:Dictionary=cubes.pop_back()
		old.mesh.queue_free()
		old.shadow.queue_free()
	while cubes.size()<total: cubes.append(_add_cube(cubes.size()))
	var moving:=absi(before-count)
	for i in cubes.size():
		var c:=cubes[i]
		c.kind=1 if i>=before else (-1 if i>=count else 0)
		# Deterministic height order keeps the same saved hit consistent on replay.
		var rank: int=(i+unit_id)%maxi(1,moving)
		c.height=side*(2.8+1.3*rank)
		c.delay=start_delay
		c.time=.34+sqrt(float(rank))*.07 if c.kind==1 else .32+rank*.045
	animated=moving>0
	set_process(animated)
	draw_at(0)

func _floor_point(index: int) -> Vector2:
	# Reserve the lower illustration for wound markers. Cycling a permuted grid
	# makes a scattered pile while leaving at least half a cube to every edge.
	var cols:=maxi(1,int((face_size.x*.84)/(side*1.38)))
	var rows:=maxi(1,int((face_size.y*.65)/(side*1.30)))
	var capacity:=rows*cols
	var slot: int=(index+unit_id*7)%capacity
	# Traverse diagonally to avoid building a straight row with the first hits.
	var row:=floori(float(slot)/cols)
	var col: int=slot%cols
	row=(row+col)%rows
	var disp:Vector2=cubes[index].jitter
	var x:=face_size.x*(.10+.8*(col+.5+disp.x)/cols)
	var y:=face_size.y*(.22+.65*(row+.5+disp.y)/rows)
	return Vector2(x,y)-position

func draw_at(elapsed: float) -> void:
	var any_moving:=false
	for i in cubes.size():
		var c:=cubes[i]
		var kind:=int(c.kind)
		var t:=clampf((elapsed-c.delay)/c.time,0,1) if kind!=0 else 1.0
		var cube:MeshInstance3D=c.mesh
		var shadow:MeshInstance3D=c.shadow
		if kind<0 and t>=1:
			cube.hide()
			shadow.hide()
			continue
		var waiting:bool=kind>0 and elapsed<c.delay
		cube.visible=not waiting
		shadow.visible=not waiting
		any_moving=any_moving or (kind!=0 and t<1.0)
		var air:=0.0
		var angle:=0.0
		if kind>0:
			# Gravity into a brief, damped rebound on the printed surface.
			if t<.72:
				var fall:=t/.72
				air=c.height*(1-fall*fall)
				angle=1.0-fall
			else:
				var bounce:=(t-.72)/.28
				air=side*.31*sin(PI*bounce)*(1-bounce)
				angle=.12*sin(PI*bounce)*(1-bounce)
		elif kind<0:
			air=side*4*t*t
			angle=t
		var base:=_floor_point(i)
		if kind>0 and target_global.is_finite():
			# During a clash, aim at the final slot until the cube is close to contact.
			var owner:=get_parent() as Control
			if owner:
				var blend:=smoothstep(0,side*2.5,air)
				base+=owner.get_global_transform().affine_inverse().basis_xform(target_global-owner.global_position)*blend
		var cols:=maxi(1,int((face_size.x*.84)/(side*1.38)))
		var rows:=maxi(1,int((face_size.y*.65)/(side*1.30)))
		var floor_z:=side*.74*floori(float(i)/(cols*rows))
		var fade:=1.0-smoothstep(.66,1,t) if kind<0 else 1.0
		var scale_factor:=side*(.68+.32*fade)
		var basis:=Basis(Vector3.RIGHT,1.00+c.pitch*angle)*Basis(Vector3.UP,c.yaw+angle*1.6)*Basis(Vector3.FORWARD,c.roll*angle)
		cube.transform=Transform3D(basis.scaled(Vector3.ONE*scale_factor),Vector3(base.x,-base.y+(floor_z+air)*.55,4+floor_z+air*.82))
		shadow.position=Vector3(base.x+side*.12,-base.y-side*.20,.1)
		shadow.scale=Vector3.ONE*(side*1.9+air*.22)
		shadow.material_override.set_shader_parameter("strength",clampf(1-air/(side*5),0,1)*.72*fade)
	surface.render_target_update_mode=SubViewport.UPDATE_ONCE
	if not any_moving:
		animated=false
		set_process(false)

func _process(dt:float) -> void:
	clock+=dt*rate
	draw_at(clock)
