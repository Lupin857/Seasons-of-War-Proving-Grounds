extends SceneTree
const Stock = preload("res://card_stock.gd")
const Tile = preload("res://map/tile_stock.gd")
const Finish = preload("res://map/wear_finish.gd")
const Preview = preload("res://map/mirage_preview.gd")
var failures := 0

func check(condition: bool, reason: String) -> void:
	if not condition:
		failures += 1
		push_error(reason)

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var card := Stock.make("res://art/map/18.webp")
	root.add_child(card)
	Tile.apply(card,false)
	Tile.expose_seed(card,24561)
	var base := card.mesh
	var lift := Tile.rim_lift(card)
	var p := {"abrasion":.5,"burnish":.15,"scratches":[],"depths":[],"visibility":[],
		"chips":[],"corners":Vector4(.7,0.,0.,0.)}
	for i in 13:
		p.scratches.append(Vector4(.5,.5,i*.13,.26))
		p.depths.append(i/12.)
		p.visibility.append(.25)
		p.chips.append(Vector4(i/13.,0.,.018,.38))
	Finish.apply(card,p)
	var params: Vector4 = card.get_instance_shader_parameter("battle_finish")
	check(params.x > .5 and params.z == 12 and params.w >= 8,"Saturate fine marks")
	check(card.mesh != base and Tile.rim_lift(card)>lift,"Corner physically lifted")
	var sample = card.get_instance_shader_parameter("scratch_a")
	check(sample.x > 0. and sample.w > 0.,"Packed stroke descriptors")
	var stage := Preview.PrintStage.new()
	root.add_child(stage)
	stage.setup()
	Finish.oil(card)
	stage.copy_wear(card)
	check(stage.stock.mesh == card.mesh,"Preview shares shape")
	check(stage.stock.get_instance_shader_parameter("scratch_a")==sample,"Preview shares strokes")
	check(stage.stock.has_meta(Finish.STAMP),"Preview inherits oil")
	Finish.apply(card,{})
	check(card.mesh == base,"Empty snapshot restores stock")
	check(not card.has_meta(Finish.STAMP),"Reset clears oil")
	Tile.flatten(card)
	card.set_instance_shader_parameter("wear_seed",-1.)
	Finish.apply(card,p)
	Finish.oil(card)
	stage.copy_wear(card)
	check(not card.has_meta(Finish.ACTIVE) and not card.has_meta(Finish.STAMP),"Back ignores marks")
	check(stage.stock.get_instance_shader_parameter("scratch_a")==Vector4.ZERO,"Private preview reset")
	check(stage.stock.mesh==Tile.meshes[false],"Back remains flat")
	stage.queue_free()
	card.queue_free()
	for i in 3: await process_frame
	if not failures: print("PASS: Wear finish packing, bend, oil, preview and privacy")
	quit(failures)
