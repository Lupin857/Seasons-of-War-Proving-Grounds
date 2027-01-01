extends RefCounted
## Dev-only fixture. Runs actual Map battles without borrowing the player's match.
const Rules = preload("res://map_rules.gd")
const Combat = preload("res://map/battle_effects.gd")
const History = preload("res://map/wear_history.gd")
const Finish = preload("res://map/wear_finish.gd")
const Mirage = preload("res://map/mirage_preview.gd")
const Lighting = preload("res://map/stage_lighting.gd")
const Tile = preload("res://map/tile_stock.gd")
const Stock = preload("res://card_stock.gd")
const WearSettings = preload("res://map/wear_settings.gd")
const STOPS := [0,3,6,10]
const SITE := 1
const UNIT := 1
const FIELD := -100 - SITE
enum { COMPARE, DUEL, LAND, INSPECT, LIBRARY }

var studio
var game := Rules.new(10,42,false)
var viewing := OptionButton.new()
var left := OptionButton.new()
var right := OptionButton.new()
var names := []
var actions: HBoxContainer
var switch_view: Button
var summary := Label.new()
var heading := Label.new()
var hint := Label.new()
var panels := []
var samples := {}
var history := History.new()
var opponents := []
var rolls := {}
var last_seed := -1
var focus_id := UNIT
var focus_n := 0
var previous := COMPARE
var displayed := COMPARE
var results := {}
var beats := {}
var fading := false

func setup(host):
	studio = host
	for item in game.state.cards.values():
		if item.kind == "unit": names.append(item.name)
	names.sort()
	for option in [left,right]:
		var role := "Card" if option == left else "Rival"
		for title in names: option.add_item("%s   /   %s   ·   %d" % [role,title,game.state.cards[title].power])
		option.fit_to_longest_item = false
		host.column.add_child(option)
	left.select(names.find("Dew Collector"))
	right.select(names.find("Man-at-arms"))
	left.tooltip_text = "Tracked card. Changing it starts a new ten-battle comparison."
	right.tooltip_text = "Next opponent. Switch freely, or reset to start a new matchup."
	left.item_selected.connect(func(_i): restart(10))
	right.item_selected.connect(func(_i): select_view(DUEL))
	actions = host.row()
	host.button(actions,"Fight +1",func(): advance(1))
	host.button(actions,"+10",func(): advance(10))
	host.button(actions,"Reset",func(): restart(0))
	switch_view = host.button(host.column,"Compare checkpoints",func():
		select_view(COMPARE if viewing.selected == DUEL else DUEL))
	summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	summary.add_theme_font_size_override("font_size",14)
	summary.add_theme_color_override("font_color",Color("#efca8c"))
	host.column.add_child(summary)
	for title in ["Compare   /   0 · 3 · 6 · 10","Live duel","Battlefield   /   0 · 3 · 6 · 10","Inspect one card","Print library"]:
		viewing.add_item(title)
	host.column.add_child(viewing)
	viewing.item_selected.connect(func(index):
		if index == INSPECT:
			focus_id = UNIT
			focus_n = opponents.size()
		select_view(index))
	for i in 4:
		var clip := Control.new()
		clip.clip_contents = true
		clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		host.area.add_child(clip)
		var stage := Mirage.PrintStage.new()
		clip.add_child(stage)
		stage.setup()
		stage.camera.environment = host.stage.camera.environment
		stage.camera.attributes = host.stage.camera.attributes
		var photo := TextureRect.new()
		photo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		photo.texture = stage.get_texture()
		photo.mouse_filter = Control.MOUSE_FILTER_IGNORE
		clip.add_child(photo)
		var tag := Button.new()
		tag.hide()
		clip.hide()
		tag.flat = true
		tag.add_theme_font_size_override("font_size",15)
		tag.add_theme_color_override("font_color",Color("#efca8c"))
		tag.tooltip_text = "Click to inspect at full size. Drag to tilt all views together."
		tag.pressed.connect(func(): inspect(i))
		host.area.add_child(tag)
		panels.append({"clip":clip,"stage":stage,"photo":photo,"tag":tag})
	for label in [heading,hint]:
		host.area.add_child(label)
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.add_theme_font_size_override("font_size",20 if label == heading else 14)
		label.add_theme_color_override("font_color",Color("#f0e2be") if label == heading else Color("#b7c6ba"))
		label.clip_text = true
	opponents.resize(10)
	opponents.fill(right.selected)

func active() -> bool:
	return viewing.selected != LIBRARY

func select_view(index:int):
	var same_view := displayed == index
	displayed = index
	viewing.select(index)
	# Keep the same reflection while inspecting checkpoints and rematching.
	if not same_view:
		studio.pan = Vector2.ZERO
		studio.zoom = 1.
	studio.refresh()

func restart(count:int):
	opponents.clear()
	results.clear()
	opponents.resize(count)
	opponents.fill(right.selected)
	last_seed = -1
	select_view(COMPARE if count >= 10 else DUEL)

func advance(count:int):
	for i in count: opponents.append(right.selected)
	select_view(DUEL)

func touch():
	if studio.clean: return
	for p in panels:
		if p.clip.visible:
			Finish.oil(p.stage.stock)
			fading = true

func update_touch():
	if not fading: return
	fading = false
	for p in panels:
		if p.clip.visible:
			p.stage.render_target_update_mode = SubViewport.UPDATE_ONCE
			if p.stage.stock.has_meta(Finish.STAMP): fading = true

func inspect(index:int):
	if viewing.selected == INSPECT:
		select_view(previous)
		return
	previous = viewing.selected
	focus_id = panels[index].id
	focus_n = panels[index].n
	select_view(INSPECT)

func _duel(opponent:int) -> Dictionary:
	# A fresh one-on-one formation has the same combat frames for a rematch.
	# Cache immutable frames, rolling only cosmetic wear with each new battle id.
	var key := Vector2i(left.selected,opponent)
	if not results.has(key):
		var formations := [[{"name":names[left.selected],"map_id":UNIT}],
			[{"name":names[opponent],"map_id":opponent+2}]]
		var state := {"map_mode":true,"first":0,"round":1,"raid":false,"raid_attacker":0,
			"players":[{"caravan":{}},{"caravan":{}}],"labels":Rules.SEATS,"scores":[0,0],
			"phase":"battle","battlefield":game.location_name(SITE)}
		results[key] = Combat.new().resolve(state,formations,game.state.combat)
	return results[key]

func _sync():
	var current := {}
	for group in WearSettings.GROUPS.values():
		for key in group: current[key] = studio.tuning.lighting[key]
	var seed_id := int(studio.number.value)
	if last_seed != seed_id or rolls != current:
		last_seed = seed_id
		rolls = current
		history = History.new()
		beats.clear()
		samples = {0:{UNIT:{},FIELD:{}}}
	for i in range(beats.size(),opponents.size()):
		var duel := _duel(opponents[i])
		var n := i+1
		history.record("%d/%d" % [seed_id,n],duel.frames,SITE,studio.tuning.lighting)
		beats[n] = duel.winner
		if n in STOPS:
			samples[n] = {UNIT:history.profile(UNIT).duplicate(true),FIELD:history.profile(FIELD).duplicate(true)}

func _name(id:int) -> String:
	if id == FIELD: return game.location_name(SITE)
	return names[left.selected if id == UNIT else id-2]

func refresh():
	var page := viewing.selected
	var library := not active()
	for control in [left,right,actions,switch_view,summary,heading,hint]: control.visible = not library
	switch_view.text = "Compare checkpoints" if page == DUEL else "View current matchup"
	for control in [studio.art,studio.mode]: control.visible = library
	for panel in panels:
		panel.tag.hide()
		panel.clip.hide()
		panel.stage.render_target_update_mode = SubViewport.UPDATE_DISABLED
	if library: return
	_sync()
	var count := opponents.size()
	var outcome := "Ready"
	if count:
		var winner: int = beats[count]
		outcome = "Draw" if winner < 0 else _name(UNIT if winner == 0 else opponents.back()+2)+" won"
	summary.text = "Battle %d   ·   %s\nHealth resets. Wear stays." % [count,outcome]
	var amount := 4
	if page == DUEL: amount = 2
	if page == INSPECT: amount = 1
	heading.text = _name(FIELD if page == LAND else UNIT)
	if page == DUEL: heading.text = "Current matchup"
	if page == INSPECT: heading.text = "%s   /   Battle %d" % [_name(focus_id),focus_n]
	hint.text = "Drag to tilt together    ·    Wheel to zoom    ·    Click a caption to inspect"
	if page == INSPECT: hint.text = "Drag to tilt    ·    Wheel to zoom    ·    Right-drag to pan"
	elif page != DUEL and count < 10: hint.text = "Fight to unlock the remaining checkpoints"
	for i in amount:
		var panel: Dictionary = panels[i]
		var id := FIELD if page == LAND else UNIT
		var n: int = STOPS[i]
		if page == DUEL:
			id = UNIT if i == 0 else right.selected+2
			n = count
		elif page == INSPECT:
			id = focus_id
			n = focus_n
		panel.id = id
		panel.n = n
		panel.tag.show()
		panel.tag.disabled = n > count
		panel.tag.text = "%d battles" % n if n <= count else "After %d battles" % n
		if page == DUEL: panel.tag.text = _name(id)
		if page == INSPECT: panel.tag.text = "Back to comparison"
		if n > count: continue
		panel.clip.show()
		var profile: Dictionary = history.profile(id) if n == count else samples[n][id]
		var stage = panel.stage
		for light in ["key","fill","bounce"]: Lighting.copy(stage[light],studio.stage[light])
		var target: MeshInstance3D = stage.stock
		var path: String = game.state.board.fields[SITE].art if id == FIELD else game.state.cards[_name(id)].art
		if target.get_meta(&"duel_id",0) != id:
			Finish.clear(target)
			target.set_meta(&"duel_id",id)
		if id == FIELD: Tile.flatten(target)
		Tile.apply(target,id == FIELD)
		target.set_surface_override_material(0,Stock._face_ink(path,false))
		target.scale = Vector3(2. if id == FIELD else 1.,1.,1.)
		Tile.expose_seed(target,(last_seed + (id*5197 if id > UNIT else 0)) & 65535,id != FIELD)
		if not studio.clean and studio.isolate.selected == 0:
			Finish.apply(target,profile)
		else:
			Finish.clear(target)

func pose():
	if not active(): return
	studio.card.hide()
	studio.paper.show()
	studio.photo.hide()
	studio.stage.render_target_update_mode = SubViewport.UPDATE_DISABLED
	var bounds: Vector2 = studio.area.size
	heading.position = Vector2(8,16)
	heading.size = Vector2(bounds.x-16,32)
	hint.position = Vector2(8,bounds.y-39.)
	hint.size = Vector2(bounds.x-16,25)
	var columns := 2
	var rows := 2
	if viewing.selected == INSPECT: columns = 1; rows = 1
	elif viewing.selected == DUEL: rows = 1
	elif viewing.selected == COMPARE and bounds.aspect() >= 1.25: columns = 4; rows = 1
	var cell := (bounds-Vector2(20,100))/Vector2(columns,rows)
	for i in panels.size():
		var p: Dictionary = panels[i]
		if not p.tag.visible or not p.has("id"): continue
		var origin := Vector2(10,51) + Vector2(i%columns,floori(float(i)/columns))*cell
		var extent := cell-Vector2(0,34)
		p.tag.position = origin+Vector2(0,extent.y)
		p.tag.size = Vector2(cell.x,30)
		if not p.clip.visible: continue
		p.clip.position = origin
		p.clip.size = extent
		var stage = p.stage
		var ratio := Stock.FACE_SIZE.aspect() * (2. if p.id == FIELD else 1.)
		var height := minf(extent.y,extent.x/ratio)
		var size := Vector2(ratio,1.)*height*float(studio.zoom)*1.1
		if columns == 4:
			# Keep each caption close to the visible card, below any enlarged crop.
			var bottom: float = extent.y*.5 + studio.pan.y + size.y*.5
			p.tag.position.y = origin.y + clampf(bottom+5.,extent.y*.5,extent.y)
		p.photo.size = size
		p.photo.position = (extent-size)*.5 + studio.pan
		var factor: float = studio.root.get_final_transform().get_scale().x
		var pixels := size*factor*1.5
		var limit := 3072. if rows*columns == 1 else 1600.
		pixels *= minf(1.,limit/maxf(pixels.x,pixels.y))
		var dims := Vector2i(pixels.ceil()).maxi(1)
		if stage.size != dims: stage.size = dims
		stage.stock.rotation_degrees = Vector3(-studio.tilt.y,0.,-studio.tilt.x)
		stage.stock.set_instance_shader_parameter("held_satin",float(studio.held))
		stage.camera.fov = rad_to_deg(2.*atan(Stock.FACE_SIZE.y*1.2/10.))
		stage.render_target_update_mode = SubViewport.UPDATE_ONCE
	studio.info.text = "%d%%   /   Seed %d" % [roundi(studio.zoom*100),int(studio.number.value)]
