extends SceneTree

# Inspect the same cloth print sampled by the 3D rug. A dark backing
# isolates stitching from the fabric's own coloured threads.
const Ink = preload("res://map_lab/printing.gd")
const L = preload("res://map_lab/layout.gd")
const Config = preload("res://map/config.gd")
const Tabletop = preload("res://map/tabletop.gd")
const DENSITY := 2.5
var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func stitches(image: Image, area: Rect2) -> int:
	var count := 0
	for y in range(roundi(area.position.y * DENSITY), roundi(area.end.y * DENSITY)):
		for x in range(roundi(area.position.x * DENSITY), roundi(area.end.x * DENSITY)):
			var pixel := image.get_pixel(x,y)
			if pixel.r > 0.16 and pixel.r > pixel.b * 1.2: count += 1
	return count

func check(ok: bool, message: String) -> void:
	if not ok:
		printerr("FAIL: ",message)
		failures += 1

func _run() -> void:
	if DisplayServer.get_name() == "headless":
		print("SKIP: mat embroidery requires a renderer")
		quit()
		return
	var cloth := Image.create(2,2,false,Image.FORMAT_RGBA8)
	cloth.fill(Color("#06142a"))
	var sheet := Ink.make_sheet(root,"mat",L.MAT,{"cloth":ImageTexture.create_from_image(cloth)},DENSITY)
	await RenderingServer.frame_post_draw
	var print_image := sheet.get_texture().get_image()
	var origin := L.location(3).position
	for slot in [L.pile(0,false),L.pile(0,true),Vector2(L.GEAR_X,L.base(0).y),L.support(0,0,1)]:
		check(stitches(print_image,L.rect(slot-origin,Vector2.ONE * 64)) > 500, "Missing cloth symbol at " + str(slot))
	for i in Config.CAP:
		var slot := L.support(0,i,Config.CAP) - origin
		for side in [-1,1]:
			var border := L.rect(slot + Vector2.DOWN * side * (L.UNIT.y * 0.5 - 3),Vector2(90,7))
			if i == 0 or i == Config.CAP-1:
				var corner := slot + Vector2((-1 if i == 0 else 1)*(L.UNIT.x*.5-12),side*(L.UNIT.y*.5-5))
				check(stitches(print_image,L.rect(corner,Vector2(20,11))) > 35,"Support row has stitched corners")
			else:
				check(stitches(print_image,border) == 0,"Open space between corners")
		if i == 0: continue
		var midpoint := (slot + L.support(0,i-1,Config.CAP) - origin) * 0.5
		check(stitches(print_image,L.rect(midpoint,Vector2(10,120))) == 0, "Support row has no dividers")
	# Use native rug dimensions so the real bindings and fringe margins
	# are included. Check each corner against its projected card space.
	cloth = Image.create(3072,622,false,Image.FORMAT_RGBA8)
	cloth.fill(Color("#06142a"))
	for seat in 2:
		var inset: Vector4 = Tabletop.RUG_INSETS[seat]
		var backing := ImageTexture.create_from_image(cloth)
		var actual := Ink.make_sheet(root,"mat",L.MAT,{"cloth":backing,"inset":inset,"rival":seat == 1},DENSITY)
		await RenderingServer.frame_post_draw
		var pixels := actual.get_texture().get_image()
		var start := Vector2(inset.x,inset.y)
		var usable := backing.get_size()-start-Vector2(inset.z,inset.w)
		var slot := L.pile(0,true)-origin
		for x in [-1,1]:
			for y in [-1,1]:
				var corner := slot+Vector2(x,y)*(L.UNIT*.5-Vector2(10,8))
				var at := (start+usable*corner/L.MAT)/backing.get_size()*L.MAT
				check(stitches(pixels,L.rect(at,Vector2(16,16)))>30,"Rug %d pile corner at %s" % [seat,at])
	if not failures: print("PASS: four embroidered symbols, both rugs' corner stitches and open gaps")
	quit(failures)
