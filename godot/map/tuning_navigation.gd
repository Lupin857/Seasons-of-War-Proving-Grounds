extends HBoxContainer

const Catalog = preload("res://map/tuning_catalog.gd")

# Keep the page names and indices stable for Reset, Copy and Send to Codex.
const GROUPS := {
	"Table and lighting": ["Materials", "Lighting", "Camera", "Standards"],
	"Cards and effects": ["Hover", "Card Motion", "Selection FX", "Sand"],
	"Sequences": ["Opening", "Shop", "Battle", "Attack"],
	"Diagnostics": ["Performance"]
}

var tabs: TabContainer
var topics := OptionButton.new()
var sections := {}
var shortcuts: Array[Dictionary] = []
var chooser := OptionButton.new()
var query := LineEdit.new()
var matches := ItemList.new()
var entries: Array[Dictionary] = []

func setup(tuning) -> void:
	tabs = tuning.pages
	tabs.tabs_visible = false
	var body := tabs.get_parent()
	body.add_child(self)
	body.move_child(self,tabs.get_index())
	body.add_child(matches)
	body.move_child(matches,tabs.get_index())
	matches.hide()
	matches.visibility_changed.connect(tuning._refresh)
	matches.item_activated.connect(_jump)
	matches.item_clicked.connect(func(index: int,_pos: Vector2,button: int):
		if button == MOUSE_BUTTON_LEFT: _jump.call_deferred(index))
	add_child(topics)
	topics.fit_to_longest_item = false
	topics.custom_minimum_size.x = 209
	topics.add_item("Browse by subject")
	for topic in Catalog.TOPICS: topics.add_item(topic)
	topics.tooltip_text = "See related settings together, even when they save to different tabs."
	topics.item_selected.connect(_browse)
	var header := body.get_child(0)
	var scope: Label = tuning._label(header,"Active tab")
	matches.visibility_changed.connect(func():
		scope.text = "Return tab" if matches.visible else "Active tab")
	header.move_child(scope,1)
	header.add_child(chooser)
	header.move_child(chooser,2)
	chooser.fit_to_longest_item = false
	chooser.allow_reselect = true
	chooser.custom_minimum_size.x = 146
	chooser.tooltip_text = "Choose a settings tab. Reset, Copy and Send apply to that tab."
	for group in GROUPS:
		chooser.add_separator(group)
		for title in GROUPS[group]:
			var page := tabs.get_node_or_null(NodePath(title)) as Control
			if page: chooser.add_item(title,tabs.get_tab_idx_from_control(page))
	chooser.item_selected.connect(func(index: int):
		_clear()
		tabs.current_tab = chooser.get_item_id(index))
	tabs.tab_changed.connect(_select)
	_select(tabs.current_tab)
	add_child(query)
	query.size_flags_horizontal = SIZE_EXPAND_FILL
	query.placeholder_text = "Search settings and previews"
	query.clear_button_enabled = true
	query.tooltip_text = "Search by name or section. Enter opens the first match. Esc clears the search."
	query.text_changed.connect(_filter)
	query.text_submitted.connect(func(_text):
		if matches.item_count: _jump.call_deferred(0))
	query.gui_input.connect(func(event):
		if event.is_action_pressed("ui_cancel"):
			_clear()
			query.release_focus()
			query.accept_event())
	_index(tuning)

func _index(tuning) -> void:
	for controls in [tuning._sliders,tuning.attack_sliders]:
		for key in controls:
			var widget: Control = controls[key]
			var row := widget.get_parent()
			var caption := row.get_child(widget.get_index()-1) as Label
			if not caption: continue
			var page := row
			var section := str(widget.get_meta("section",""))
			while page.get_parent() != tabs:
				if page is FoldableContainer: section = page.title
				page = page.get_parent()
			var path := str(page.name)+"  /  "+section+"  /  "+caption.text
			widget.accessibility_name = path
			var words: String = (path+" "+str(key).replace("_"," ")+" "+Catalog.ALIASES.get(section,"")).to_lower()
			words += " "+Catalog.KEYWORDS.get(key,"")
			if section == "Water bowls" and key != "coin_diameter": words += " brass"
			var entry := {"label":path,"words":words,"control":widget,"page":page,"section":section}
			entries.append(entry)
			_register(entry)
	# Link to the existing tools without invoking their actions or reading dynamic match text.
	_shortcut("Standards","Replacement preview",tuning.get_node("StandardPreview").outcome)
	_shortcut("Lighting","Lighting presets and diagnostics",tabs.get_node("Lighting").find_children("*","MenuButton",true,false).front())
	_shortcut("Shop","Shop sandbox",tuning.shop_rows.find_children("*","OptionButton",true,false).front())
	_shortcut("Battle","Test scenarios",tuning.battle_rows.find_children("*","OptionButton",true,false).front())
	_shortcut("Attack","Test duel setup",tuning.duel_rows.find_children("*","OptionButton",true,false).front())
	_shortcut("Attack","Duel replay",tuning.attack_rows.find_children("*","Button",true,false).front())
	_shortcut("Opening","Opening replay",tabs.get_node("Opening").find_children("*","OptionButton",true,false).front())
	_shortcut("Performance","Frame timing and GPU",tuning.diagnostics.pin)

func _shortcut(tab: String, section: String, widget: Control) -> void:
	var path := tab+"  /  "+section
	var entry := {"label":path,"words":path.to_lower()+" "+Catalog.ALIASES.get(section,""),
		"control":widget,"page":tabs.get_node(tab),"section":section}
	shortcuts.append(entry)
	_register(entry)

func _register(entry: Dictionary) -> void:
	if not sections.has(entry.section): sections[entry.section] = {}
	var pages: Dictionary = sections[entry.section]
	if not pages.has(entry.page.name): pages[entry.page.name] = entry

func _browse(index: int) -> void:
	if index == 0:
		_clear()
		return
	topics.select(index)
	query.clear()
	matches.clear()
	tabs.hide()
	matches.show()
	for section in Catalog.TOPICS[topics.text]:
		for entry in sections.get(section,{}).values():
			_result(entry,Catalog.LABELS.get(section,section)+"   /   "+str(entry.page.name))

func _result(entry: Dictionary, label: String) -> void:
	var index := matches.add_item(label)
	matches.set_item_metadata(index,entry)
	matches.set_item_tooltip(index,entry.control.tooltip_text)

func _select(index: int) -> void:
	for i in chooser.item_count:
		if not chooser.is_item_separator(i) and chooser.get_item_id(i) == index:
			chooser.select(i)
			return

func _clear() -> void:
	query.clear()
	_filter("")

func _filter(text: String) -> void:
	topics.select(0)
	matches.clear()
	var terms := text.strip_edges().to_lower().split(" ",false)
	tabs.visible = terms.is_empty()
	matches.visible = not tabs.visible
	matches.custom_minimum_size = tabs.custom_minimum_size
	if tabs.visible: return
	for entry in entries + shortcuts:
		var found := true
		for term in terms:
			if not entry.words.contains(term):
				found = false
				break
		if found:
			_result(entry,entry.label)
	if matches.item_count == 0:
		matches.add_item("No matching settings")
		matches.set_item_disabled(0,true)

func _jump(index: int) -> void:
	if index < 0 or index >= matches.item_count or matches.is_item_disabled(index): return
	var entry: Dictionary = matches.get_item_metadata(index)
	_clear()
	tabs.current_tab = tabs.get_tab_idx_from_control(entry.page)
	var widget: Control = entry.control
	var parent := widget.get_parent()
	var section: FoldableContainer
	while parent != tabs:
		if parent is FoldableContainer:
			parent.folded = false
			section = parent
		parent = parent.get_parent()
	widget.grab_focus()
	await get_tree().process_frame
	if not is_instance_valid(widget): return
	parent = widget.get_parent()
	while parent != tabs:
		if parent is ScrollContainer:
			parent.ensure_control_visible(widget)
			if section:
				parent.scroll_vertical += roundi(section.global_position.y-parent.global_position.y)
				parent.ensure_control_visible(widget)
		parent = parent.get_parent()
