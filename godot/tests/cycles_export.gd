extends RefCounted

# Freeze the actual PlaneMesh topology, shader displacement, camera and maps.
# World coordinates remain Godot Y-up. Blender maps (x,y,z) to (x,-z,y).
const DIR := "res://../.playtest/"

static func _xyz(v: Vector3) -> Array:
	return [v.x,v.y,v.z]

static func _rgb(c: Color) -> Array:
	var linear := c.srgb_to_linear()
	return [linear.r,linear.g,linear.b]

static func _texture(mat: ShaderMaterial, key: String, name: String) -> Image:
	var tex: Texture2D = mat.get_shader_parameter(key)
	if not tex: return null
	var img := tex.get_image()
	if not img or (img.is_compressed() and img.decompress() != OK): return null
	if img.has_mipmaps(): img.clear_mipmaps()
	if img.save_png(ProjectSettings.globalize_path(DIR+name)) != OK: return null
	return img

# Mirror the paper branch of opening_roll.gdshader and opening_spool.gdshaderinc.
static func _bend(uv: Vector2, m: Dictionary) -> Vector3:
	var x: float = (uv.x-.5)*m.span.x
	var z: float = (uv.y-.5)*m.span.y
	var at := absf(x)
	var arc := maxf(0.,at-m.front)
	var y: float = m.lift
	if arc>0.:
		var inner := sqrt(m.core2+2.*m.pitch*maxf(0.,m.extent-at))
		var angle: float = 2.*arc/(inner+m.outer)
		x = signf(x)*(m.front+inner*sin(angle))
		y += m.outer-inner*cos(angle)
	var ey := minf(uv.y,1.-uv.y)
	var edge := 1.-smoothstep(0.,.115,ey)
	var lag: float = m.front-at
	var gust := exp(-2.*(lag-.87)*(lag-.87))*smoothstep(0.,.46,lag)
	var beat := sin(m.phase*44.+z*2.4+x*1.7)
	var flutter := (.54+.46*beat)*smoothstep(.83,1.,at/m.extent)*(.32+edge)*smoothstep(0.,.28,lag)
	y += m.wave*m.settle*.19*(gust*(.92+.2*beat)+flutter)
	var side := 1.-smoothstep(.017,.054,minf(uv.x,1.-uv.x))
	var along := uv.y*23.+uv.x*5.
	var ripple := .072+.034*sin(along)+.021*sin(along*2.7)
	var end := (1.-smoothstep(0.,.052,ey))*smoothstep(.26,.38,absf(uv.x-.5))
	y += (side*ripple+end*(.061+.033*cos(uv.x*59.)+.048*side))*m.fold*(1.-smoothstep(0.,.32,arc))
	return Vector3(x,y,z)

static func _mesh(node: MeshInstance3D, paper: bool, settings: Dictionary) -> Dictionary:
	var mat: ShaderMaterial = node.material_override
	var label := "cycles-paper" if paper else "cycles-wood"
	var art := label+".png"
	var reverse := "cycles-reverse.png" if paper else art
	var relief := label+"-relief.png"
	if not _texture(mat,"printed" if paper else "surface_art",art): return {}
	if paper and not _texture(mat,"reverse_art",reverse): return {}
	var img := _texture(mat,"relief_map",relief)
	if not img: return {}
	var m := {"span":mat.get_shader_parameter("span")}
	var scale_uv := Vector2.ONE
	if paper:
		var phase: float = mat.get_shader_parameter("unroll_phase")
		var curl: float = mat.get_shader_parameter("curl")
		m.phase = phase
		m.extent = m.span.x*.5
		m.front = m.extent*lerpf(.058,1.,smoothstep(0.,.89,phase))
		m.core2 = pow(.14*(.72+.28*curl),2.)
		m.pitch = .007*(.58+.42*curl)
		m.outer = sqrt(m.core2+2.*m.pitch*(m.extent-m.front))
		m.lift = mat.get_shader_parameter("lift")
		m.wave = mat.get_shader_parameter("wave")
		m.fold = 1.+.30*settings.light_fold_depth
		m.settle = smoothstep(.14,.3,phase)*(1.-smoothstep(.76,1.,phase))
		for level in 3:
			img.resize(img.get_width() >> 1,img.get_height() >> 1,Image.INTERPOLATE_BILINEAR)
	else:
		scale_uv = m.span/(11.2*mat.get_shader_parameter("grain_scale"))
	var height: float = mat.get_shader_parameter("height_strength")
	var arrays := node.mesh.surface_get_arrays(0)
	var vs: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var ix: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var vertices := []
	var normals := []
	var coords := []
	var faces := []
	var dx := Vector2(.012/m.span.x,0.)
	var dz := Vector2(0.,.012/m.span.y)
	var world := node.global_transform
	var basis := world.basis.inverse().transposed()
	for i in vs.size():
		var p := uv[i]
		var v := vs[i]
		var n := Vector3.UP
		if paper:
			var width_dir := _bend(p+dx,m)-_bend(p-dx,m)
			var depth_dir := _bend(p+dz,m)-_bend(p-dz,m)
			n = depth_dir.cross(width_dir).normalized()
			var pos := p.clamp(Vector2(.005,.005),Vector2(.995,.995))*Vector2(img.get_size())-Vector2(.5,.5)
			var x := floori(pos.x)
			var y := floori(pos.y)
			var a := lerpf(img.get_pixel(x,y).b,img.get_pixel(x+1,y).b,pos.x-x)
			var b := lerpf(img.get_pixel(x,y+1).b,img.get_pixel(x+1,y+1).b,pos.x-x)
			v = _bend(p,m)+n*((lerpf(a,b,pos.y-y)-.5)*.0019*height)
		else:
			p = (p-Vector2(.5,.5))*scale_uv+Vector2(.5,.5)
		vertices.append(_xyz(world*v))
		normals.append(_xyz((basis*n).normalized()))
		coords.append([p.x,p.y])
	for i in range(0,ix.size(),3):
		faces.append([ix[i],ix[i+2],ix[i+1]])
	var tint: Color = mat.get_shader_parameter("tint")
	return {"vertices":vertices,"normals":normals,"uv":coords,"faces":faces,
		"art":art,"reverse":reverse,"relief":relief,"tint":_rgb(tint),
		"brightness":.96 if paper else mat.get_shader_parameter("wood_brightness"),
		"roughness":.87*settings.light_paper_rough if paper else (.52+.14*minf(settings.light_wood_finish,1.))*settings.light_wood_rough,
		"relief_strength":mat.get_shader_parameter("relief_strength")*(.69 if paper else .64),
		"height_strength":height}

static func save(screen) -> bool:
	var cam: Camera3D = screen.table.cam
	var sun: DirectionalLight3D = screen.table.sun
	var env: Environment = screen.map_environment
	var size := cam.get_viewport().get_visible_rect().size
	var xf := cam.get_camera_transform()
	var lens := cam.get_camera_projection()
	var basis := xf.basis
	var scene := {"camera":{"position":_xyz(xf.origin),"basis":[_xyz(basis.x),_xyz(basis.y),_xyz(basis.z)],
		"fov":rad_to_deg(2.*atan(1./lens.y.y)),"width":int(size.x),"height":int(size.y),"shift":[lens.z.x,lens.z.y]},
		"sun":{"direction":_xyz(-sun.global_basis.z),"color":_rgb(sun.light_color),"energy":sun.light_energy,
		"diameter":sun.light_angular_distance,"ambient_energy":env.ambient_light_energy,"ambient_color":_rgb(env.ambient_light_color)}}
	var settings: Dictionary = screen.hover_preview.tuning.lighting
	var roll = screen.opening.roll
	for entry in roll.planes:
		if entry.paper and entry.mat.shader == roll.Roll:
			scene.paper = _mesh(entry.node,true,settings)
	for node in screen.board.root.get_children():
		if node is MeshInstance3D and node.material_override == screen.tabletop.layers[screen.tabletop.materials.wood]:
			scene.wood = _mesh(node,false,settings)
	if not scene.get("paper",{}).get("faces",[]) or not scene.get("wood",{}).get("faces",[]): return false
	var file := FileAccess.open(DIR+"cycles-scene.json",FileAccess.WRITE)
	if not file: return false
	file.store_string(JSON.stringify(scene,"",false,true))
	file.flush()
	print("CYCLES EXPORT ",scene.camera," ",scene.sun," faces ",scene.paper.faces.size())
	return file.get_error() == OK
