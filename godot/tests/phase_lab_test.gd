extends SceneTree

const Shop = preload("res://shop.gd")
const Fixture = preload("res://phase_lab_fixture.gd")
const Mobilize = preload("res://mobilize_screen.gd")
const Battle = preload("res://battle_screen.gd")
const Motion = preload("res://game_motion.gd")
const Stock = preload("res://card_stock.gd")
var failures := 0

class TestShop extends Shop:
	func _restore() -> bool:
		versus_ai = false
		rules.setup(false,false,111)
		return true

	func _store() -> void:
		pass

func check(ok: bool, message: String) -> void:
	if ok: return
	failures += 1
	push_error(message)

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	root.size = Vector2i(1280,800)
	var app := TestShop.new()
	var table := preload("res://table.tscn").instantiate()
	table.name = "Table"
	app.add_child(table)
	root.add_child(app)
	await create_timer(2.6).timeout
	var live_rules = app.rules
	var live_state: Dictionary = live_rules.save_state()
	await app._open_lab()
	var lab = app.lab
	check(is_instance_valid(lab) and app.rules != live_rules,"Table Lab owns a separate match")
	if not is_instance_valid(lab):
		quit(1)
		return
	var fixture := Fixture.build(73,6,true)
	var repeat := Fixture.build(73,6,true)
	var other := Fixture.build(74,9,false)
	check(fixture.rules.snapshot().offers==repeat.rules.snapshot().offers,"Fixed seed restores the same Shop offers")
	check(fixture.drafts[0].deck==repeat.drafts[0].deck,"Fixed seed restores the same formation and gear")
	check(fixture.drafts[0].deck!=other.drafts[0].deck,"Different configuration changes the formation")
	lab.effect_checks.animations.button_pressed = false
	lab.sliders.battle_motion.value = 1.8
	check(Motion.skip_visuals() and is_equal_approx(Motion.duration("battle_motion",1.0),1.8),"Live lab controls override motion")
	lab.phase_picker.select(1)
	lab.phase_picker.item_selected.emit(1)
	await process_frame
	check(app.phase_screen is Mobilize,"Phase picker opens the real Mobilize editor")
	if app.phase_screen is Mobilize:
		check(not app.phase_screen.cards_on_mat().is_empty(),"Mobilize lab shows the formation without a private handoff")
		check(app.draft.deck==fixture.drafts[0].deck,"Mobilize mounts the seeded formation")
		await app._lock_deck()
	check(app.phase_screen is Battle and lab.phase()=="battle","Locking a lab formation plays a real battle with the seeded rival")
	if app.phase_screen is Battle:
		var screen = app.phase_screen
		lab.effect_checks.battle_notes.button_pressed = false
		lab.effect_checks.battle_ink.button_pressed = false
		lab.effect_checks.battle_sounds.button_pressed = false
		check(not screen.show_ability_notes and not screen.show_ink and not screen.play_sounds,"Battle applies all three lab effect toggles")
		await process_frame
		var arts: Array[Node] = screen.slot_faces[0][0].find_children("Art","TextureRect",true,false)
		var unit: String = screen.frames[0].snap[0].deck[0].name
		check(not arts.is_empty() and arts.back().texture==Stock.source_art(unit),"Battle board uses the original unit print")
		check(app.table.seat_fold_materials.values().any(func(material):
			return material is ShaderMaterial and material.shader==preload("res://phase_card_print.gdshader")),
			"Native Caravan applies the unshaded print while folded")
	lab.equipment.button_pressed = false
	await process_frame
	check(app.lab_drafts[0].deck.all(func(unit): return not unit.has("gear")),"Gear toggle regenerates the fixture without attachments")
	app._exit_lab()
	check(app.rules==live_rules and app.rules.save_state()==live_state,"Exiting restores the live match exactly")
	check(Motion.preview.is_empty(),"Exiting clears lab motion overrides")
	print("Table Lab integration checks: %d failure(s)" % failures)
	quit(failures)
