extends RefCounted

# Export only the visible viewer scene, never look up private card identities.
const Source = preload("res://tests/cycles_export.gd")
const DIR := "res://../.playtest/"
var images := {}
var parts := []
var counts := {}
var skipped := {}
var fold_scale := 1.

func _tex(tex: Texture2D) -> String:
	if not tex: return ""
	if images.has(tex): return images[tex]
	var img := tex.get_image()
	if not img or (img.is_compressed() and img.decompress() != OK): return ""
	if img.has_mipmaps(): img.clear_mipmaps()
	var filename := "board-map-%03d.png" % images.size()
	if img.save_png(ProjectSettings.globalize_path(DIR+filename)) != OK: return ""
	images[tex] = filename
	return filename

func _appearance(mat: Material) -> Dictionary:
	var d := {"art":"","relief":"","tint":[1.,1.,1.],"roughness":.65,"metallic":0.,
		"alpha":false,"brightness":1.,"relief_strength":.5,"kind":"other","source":""}
	if mat is BaseMaterial3D:
		if mat.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED or mat.albedo_color.a < .5: return {}
		d.art = _tex(mat.albedo_texture)
		d.tint = Source._rgb(mat.albedo_color)
		d.roughness = mat.roughness
		d.metallic = mat.metallic
		d.alpha = mat.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED
		return d
	if not mat is ShaderMaterial or not mat.shader: return {}
	var key: String = mat.shader.resource_path.get_file().get_basename()
	d.source = key
	match key:
		"table_surface":
			var kind: int = mat.get_shader_parameter("kind")
			d.kind = ["wood","paper","rug"][kind]
			d.art = _tex(mat.get_shader_parameter("surface_art"))
			d.relief = _tex(mat.get_shader_parameter("relief_map"))
			d.tint = Source._rgb(mat.get_shader_parameter("tint"))
			d.alpha = kind != 0
			if d.alpha: d.mask = _tex(mat.get_shader_parameter("outline"))
			d.roughness = [.66,.87,.94][kind]
			d.relief_strength = float(mat.get_shader_parameter("relief_strength"))*[.64,.69,.7][kind]
			d.brightness = mat.get_shader_parameter("wood_brightness") if kind == 0 else .96
		"card_print","phase_card_print","pile_card_print","order_erosion","inspector_print":
			d.kind = "card"
			d.art = _tex(mat.get_shader_parameter("print_art"))
			d.brightness = .81
			d.roughness = .58
			var tint = mat.get_shader_parameter("print_tint")
			if tint is Color: d.tint = Source._rgb(tint)
		"pressed_edge":
			d.tint = [.78,.735,.636]
		"water_coin":
			d.kind = "coin"
			d.art = _tex(mat.get_shader_parameter("coin_art"))
			d.relief = _tex(mat.get_shader_parameter("wave_relief"))
			d.metallic = .48
			d.roughness = .38
		"standard_cloth":
			d.kind = "cloth"
			d.mark = _tex(mat.get_shader_parameter("print_face"))
			d.art = _tex(mat.get_shader_parameter("weave"))
			d.roughness = .89
		"bell_dome","brass_hardware","standard_brass","bowl_brass":
			d.kind = "brass"
			d.dome = key == "bell_dome"
			d.art = _tex(mat.get_shader_parameter("brass"))
			d.relief = _tex(mat.get_shader_parameter("brass_detail"))
			d.metallic = .8
			d.roughness = .36
			if key == "bowl_brass": d.brightness = .59
			if key == "brass_hardware":
				d.art = ""
				d.tint = Source._rgb(mat.get_shader_parameter("tint"))
				d.roughness = mat.get_shader_parameter("satin")
		_:
			skipped[key] = skipped.get(key,0)+1
			return {}
	return d

func _height(p: Vector2, rug: bool, s: Vector4) -> float:
	var edge := p.min(Vector2.ONE-p)
	if not rug:
		var along := p.y*23.+p.x*5.
		var side := 1.-smoothstep(.017,.054,edge.x)
		var tip := (1.-smoothstep(0.,.052,edge.y))*smoothstep(.26,.38,absf(p.x-.5))
		return fold_scale*(side*(.072+.034*sin(along)+.021*sin(along*2.7))+tip*(.061+.033*cos(p.x*59.)+.048*side))
	var inset := Vector4(31,28,46,27).lerp(Vector4(19,12,12,15),s.x)/Vector4(3072,622,3072,622)
	edge = (p-Vector2(inset.x,inset.y)).min(Vector2.ONE-p-Vector2(inset.z,inset.w))*Vector2(7.26,1.)
	var b := minf(edge.x,edge.y)
	var t := sin(p.x*199.+p.y*16.+s.x*3.91)
	var w := sin(p.x*59.+p.y*7.+s.x*3.91)+.45*t
	var corner := (1.-smoothstep(0.,.24,edge.x))*(1.-smoothstep(0.,.17,edge.y))
	var lift := (.016+.002*t)*(1.-smoothstep(.002,.027,absf(b-.018)))*s.y
	lift += s.z*(1.-smoothstep(.018,.075,b))*(.009+.007*w)
	lift += corner*.047*s.w*(.71+.26*cos(s.x*3.91+p.x*3.+p.y*5.))
	return maxf(-.019,lift*(1.-smoothstep(.01,.082,-edge.x))-(1.-smoothstep(0.,.024,b))*.017)

func _panel(points: PackedVector3Array, p: Vector2) -> Vector3:
	var g := p.clampf(0.,1.)*Vector2(16,8)
	var a := mini(floori(g.x),15)
	var b := mini(floori(g.y),7)
	var k := b*17+a
	return points[k].lerp(points[k+1],g.x-a).lerp(points[k+17].lerp(points[k+18],g.x-a),g.y-b)

# Mirror sheet_height's fixed level-three blue channel, with bilinear filtering.
func _sheet(img: Image, p: Vector2) -> float:
	var pos := p.clampf(.005,.995)*Vector2(img.get_size())-Vector2(.5,.5)
	var x := clampi(floori(pos.x),0,img.get_width()-2)
	var y := clampi(floori(pos.y),0,img.get_height()-2)
	var a := lerpf(img.get_pixel(x,y).b,img.get_pixel(x+1,y).b,pos.x-x)
	var b := lerpf(img.get_pixel(x,y+1).b,img.get_pixel(x+1,y+1).b,pos.x-x)
	return (lerpf(a,b,pos.y-y)-.5)*.0019

func _part(mesh: Mesh, surface: int, mat: Material, world: Transform3D) -> void:
	if absf(world.basis.determinant())<1e-12: return
	var d := _appearance(mat)
	if d.is_empty(): return
	var arr := mesh.surface_get_arrays(surface)
	if arr.is_empty(): return
	var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var basis := world.basis.inverse().transposed()
	var s := Vector4.ZERO
	var dim := Vector2.ONE
	var panel := PackedVector3Array()
	var thick := .005
	var relief: Image
	var strength := 0.
	if d.kind == "cloth":
		panel = mat.get_shader_parameter("panel")
		thick = mat.get_shader_parameter("cloth_thickness")
		d.uv2 = []
	if d.source == "table_surface":
		dim = mat.get_shader_parameter("span")
		if d.kind == "wood": dim /= 11.2*mat.get_shader_parameter("grain_scale")
		elif d.relief:
			strength = mat.get_shader_parameter("height_strength")
			relief = Image.load_from_file(ProjectSettings.globalize_path(DIR+d.relief))
			for level in 3:
				relief.resize(relief.get_width() >> 1,relief.get_height() >> 1,Image.INTERPOLATE_BILINEAR)
		if d.kind == "rug": s = Vector4(mat.get_shader_parameter("cloth_phase"),mat.get_shader_parameter("cloth_thickness"),mat.get_shader_parameter("cloth_ripple"),mat.get_shader_parameter("cloth_corner"))
	var du := Vector2(.012/dim.x,0)
	var dv := Vector2(0,.012/dim.y)
	d.vertices = []
	d.faces = []
	d.normals = []
	d.uv = []
	for i in verts.size():
		var v := verts[i]
		var n: Vector3 = arr[Mesh.ARRAY_NORMAL][i] if arr[Mesh.ARRAY_NORMAL] != null else Vector3.UP
		var p: Vector2 = arr[Mesh.ARRAY_TEX_UV][i] if arr[Mesh.ARRAY_TEX_UV] != null else Vector2.ZERO
		match d.kind:
			"wood": p = (p-Vector2(.5,.5))*dim+Vector2(.5,.5)
			"paper","rug":
				var rug: bool = d.kind == "rug"
				v.y += _height(p,rug,s)
				if relief: v.y += _sheet(relief,p)*strength
				n = Vector3(_height(p-du,rug,s)-_height(p+du,rug,s),.024,_height(p-dv,rug,s)-_height(p+dv,rug,s))
			"coin": p = Vector2(.5,.5)+Vector2(p.x*signf(v.y),p.y)*.90
			"brass":
				if d.dome: p = Vector2(v.x,v.z)*(.45/.81)+Vector2(.5,.5)
				elif d.source == "bowl_brass": p = p*.45+Vector2(.5,.5)
			"cloth":
				var q: Vector2 = arr[Mesh.ARRAY_TEX_UV2][i]
				var r: float = arr[Mesh.ARRAY_COLOR][i].r
				d.uv2.append([q.x,q.y])
				if q.x>=0.:
					var down := _panel(panel,p+Vector2(0,.025))-_panel(panel,p-Vector2(0,.025))
					var right := _panel(panel,p+Vector2(.028,0))-_panel(panel,p-Vector2(.028,0))
					n = down.cross(right).normalized()
					v += _panel(panel,p)-Vector3((p.x-.5)*.45,-q.y,0.)+n*(r-.5)*thick
				else:
					var pin := roundi(q.y)
					var arm := absf(p.y*2.-1.)
					v += (panel[pin]-Vector3((pin-8)*.028125,0,0))*(.48*smoothstep(.75,.875,arm)+.52*smoothstep(.875,1.,arm))+n*r*thick*.8
		d.vertices.append(Source._xyz(world*v))
		d.normals.append(Source._xyz((basis*n).normalized()))
		d.uv.append([p.x,p.y])
	var ix: PackedInt32Array = arr[Mesh.ARRAY_INDEX] if arr[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
	var flip := world.basis.determinant()>0.
	for i in range(0,verts.size() if ix.is_empty() else ix.size(),3):
		var a := i if ix.is_empty() else ix[i]
		var b := i+1 if ix.is_empty() else ix[i+1]
		var c := i+2 if ix.is_empty() else ix[i+2]
		if a!=b and b!=c and a!=c: d.faces.append([a,c,b] if flip else [a,b,c])
	if d.faces.is_empty(): return
	d.name = "%s-%03d" % [d.source if d.source else d.kind,parts.size()]
	parts.append(d)
	counts[d.source] = counts.get(d.source,0)+1

func _visit(node: Node) -> void:
	if node is Viewport: return
	if node is MeshInstance3D and node.is_visible_in_tree() and node.mesh and node.transparency < .99:
		for s in node.mesh.get_surface_count():
			_part(node.mesh,s,node.get_active_material(s),node.global_transform)
	if node is MultiMeshInstance3D and node.is_visible_in_tree() and node.multimesh:
		var mm: MultiMesh = node.multimesh
		if mm.mesh and mm.transform_format == MultiMesh.TRANSFORM_3D:
			for s in mm.mesh.get_surface_count():
				var mat: Material = node.material_override if node.material_override else mm.mesh.surface_get_material(s)
				if _appearance(mat).is_empty(): continue
				for k in (mm.instance_count if mm.visible_instance_count<0 else mm.visible_instance_count):
					_part(mm.mesh,s,mat,node.global_transform*mm.get_instance_transform(k))
	for child in node.get_children(): _visit(child)

static func save(screen) -> bool:
	var exporter := new()
	exporter.fold_scale = 1.+.30*screen.hover_preview.tuning.lighting.light_fold_depth
	var cam: Camera3D = screen.table.cam
	var sun: DirectionalLight3D = screen.table.sun
	var env: Environment = screen.map_environment
	var size := cam.get_viewport().get_visible_rect().size
	var xf := cam.get_camera_transform()
	var lens := cam.get_camera_projection()
	var basis := xf.basis
	exporter._visit(screen.table)
	if screen.table != screen.board.root and not screen.table.is_ancestor_of(screen.board.root):
		exporter._visit(screen.board.root)
	var scene := {"camera":{"position":Source._xyz(xf.origin),"basis":[Source._xyz(basis.x),Source._xyz(basis.y),Source._xyz(basis.z)],
		"fov":rad_to_deg(2.*atan(1./lens.y.y)),"width":int(size.x),"height":int(size.y),"shift":[lens.z.x,lens.z.y]},
		"sun":{"direction":Source._xyz(-sun.global_basis.z),"color":Source._rgb(sun.light_color),"energy":sun.light_energy,
		"diameter":sun.light_angular_distance,"ambient_energy":env.ambient_light_energy,"ambient_color":Source._rgb(env.ambient_light_color)},
		"meshes":exporter.parts}
	print("BOARD EXPORT ",exporter.counts," skipped ",exporter.skipped," textures ",exporter.images.size())
	var file := FileAccess.open(DIR+"full-scene.json",FileAccess.WRITE)
	if not file or exporter.parts.is_empty(): return false
	file.store_string(JSON.stringify(scene,"",false))
	file.flush()
	return file.get_error()==OK
