extends VBoxContainer

const BUDGET := 1000.0 / 60.0
const WINDOW := 600
var overlay := Label.new()
var pin := CheckButton.new()
var headline := Label.new()
var details := Label.new()
var graph := Control.new()
var samples := PackedFloat64Array()
var cpu_times := PackedFloat64Array()
var gpu_times := PackedFloat64Array()
var previous := 0
var next_update := 0
var viewport_rid := RID()
const Feel = preload("res://map/feel.gd")
const TESTS := ["Current settings", "No sun shadows", "Hard sun shadows", "No ambient occlusion",
	"2× MSAA", "No MSAA", "No selection sand", "75% 3D resolution", "VSync off", "60 FPS cap"]
var picker := OptionButton.new()
var comparison := Label.new()
var screen
var undo := Callable()
var settle := 0
var reference := 0.0
var reference_gpu := 0.0

func configure(owner_screen) -> void:
	screen = owner_screen
	picker.set_item_disabled(3,screen.map_environment == null)
	var pages: TabContainer = screen.hover_preview.tuning.pages
	var tab := pages.get_tab_idx_from_control(get_parent())
	pages.tab_changed.connect(func(index):
		if index != tab: restore_test())

func _override(target: Object, key: StringName, value: Variant) -> void:
	var original = target.get(key)
	undo = func():
		if is_instance_valid(target): target.set(key,original)
	target.set(key,value)

func restore_test() -> void:
	if undo.is_valid():
		undo.call()
		undo = Callable()
		picker.select(0)
		clear_history()
		settle = 30
	reference = 0.
	comparison.text = "Choose one temporary test. Restore returns to current settings."

func choose(index: int) -> void:
	if picker.is_item_disabled(index): return
	if index == 0:
		restore_test()
		return
	if undo.is_valid():
		undo.call()
	else:
		if samples.size() >= 30:
			reference = _percentile(samples)
			reference_gpu = _percentile(gpu_times)
	var vp := get_viewport()
	var sun: DirectionalLight3D = screen.table.sun
	match index:
		1: _override(sun, &"shadow_enabled", false)
		2: _override(sun, &"light_angular_distance", 0.)
		3: _override(screen.map_environment, &"ssao_enabled", false)
		4: _override(vp, &"msaa_3d", Viewport.MSAA_2X)
		5: _override(vp, &"msaa_3d", Viewport.MSAA_DISABLED)
		6:
			var density: float = Feel.values.density_fx
			undo = func(): Feel.values.density_fx = density
			Feel.values.density_fx = 0.
		7: _override(vp, &"scaling_3d_scale", .75)
		8:
			var old := DisplayServer.window_get_vsync_mode()
			undo = func(): DisplayServer.window_set_vsync_mode(old)
			DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		9: _override(Engine, &"max_fps", 60)
	picker.select(index)
	clear_history()
	settle = 30
	comparison.text = "Waiting for the renderer to settle…"

func _ready() -> void:
	size_flags_horizontal = SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 12)
	overlay.hide()
	overlay.mouse_filter = MOUSE_FILTER_IGNORE
	overlay.position = Vector2(12, 12)
	var plate := StyleBoxFlat.new()
	plate.bg_color = Color("18130ee8")
	plate.set_content_margin_all(8)
	overlay.add_theme_stylebox_override("normal", plate)
	headline.add_theme_font_size_override("font_size", 20)
	headline.add_theme_color_override("font_color", Color("ffda90"))
	add_child(headline)
	graph.custom_minimum_size.y = 108
	graph.draw.connect(_plot)
	add_child(graph)
	details.add_theme_constant_override("line_spacing", 6)
	add_child(details)
	var legend := Label.new()
	legend.text = "Last 600 frames   ·   1% low uses the slowest 1% of frames."
	legend.add_theme_font_size_override("font_size", 14)
	add_child(legend)
	var row := HBoxContainer.new()
	add_child(row)
	pin.text = "Pin FPS while playing"
	pin.tooltip_text = "Keep the overlay and selected test active while F6 is hidden. Changing tabs restores the original settings."
	row.add_child(pin)
	var spacer := Control.new()
	spacer.size_flags_horizontal = SIZE_EXPAND_FILL
	row.add_child(spacer)
	pin.toggled.connect(func(_value): _sync())
	var reset := Button.new()
	reset.text = "Clear history"
	reset.pressed.connect(clear_history)
	var controls := HBoxContainer.new()
	add_child(controls)
	for title in TESTS: picker.add_item(title)
	picker.size_flags_horizontal = SIZE_EXPAND_FILL
	controls.add_child(picker)
	picker.tooltip_text = "Each test changes one setting. Wait 30 frames after switching. Negative frame change means faster."
	picker.item_selected.connect(choose)
	var restore := Button.new()
	restore.text = "Restore"
	controls.add_child(restore)
	restore.pressed.connect(restore_test)
	comparison.add_theme_font_size_override("font_size", 14)
	add_child(comparison)
	restore_test()
	row.add_child(reset)
	visibility_changed.connect(_sync)
	_sync()

func _exit_tree() -> void:
	_stop()

func _stop() -> void:
	restore_test()
	if viewport_rid.is_valid():
		RenderingServer.viewport_set_measure_render_time(viewport_rid, false)
		viewport_rid = RID()
	set_process(false)

func _sync() -> void:
	if not is_inside_tree(): return
	overlay.visible = pin.button_pressed and not is_visible_in_tree()
	if is_visible_in_tree() or pin.button_pressed:
		if not viewport_rid.is_valid():
			viewport_rid = get_viewport().get_viewport_rid()
			RenderingServer.viewport_set_measure_render_time(viewport_rid, true)
			clear_history()
			set_process(true)
	else:
		_stop()

func clear_history() -> void:
	samples.clear()
	cpu_times.clear()
	gpu_times.clear()
	previous = 0
	next_update = 0
	headline.text = "Collecting frames…"
	overlay.text = headline.text
	details.text = ""
	graph.queue_redraw()

func _process(_delta: float) -> void:
	if settle > 0:
		settle -= 1
		return
	var now := Time.get_ticks_usec()
	if previous and now > previous:
		if samples.size() >= WINDOW:
			samples.remove_at(0)
			cpu_times.remove_at(0)
			gpu_times.remove_at(0)
		samples.append((now - previous) * .001)
		cpu_times.append(RenderingServer.viewport_get_measured_render_time_cpu(viewport_rid))
		gpu_times.append(RenderingServer.viewport_get_measured_render_time_gpu(viewport_rid))
	previous = now
	if now < next_update or samples.size() < 10: return
	next_update = now + 200000
	var ordered := samples.duplicate()
	ordered.sort()
	var n := ordered.size()
	var worst := ceili(n * .01)
	var tail := 0.0
	var late := 0
	var recent := 0.0
	for i in worst: tail += ordered[n-1-i]
	for ms in ordered:
		if ms > BUDGET: late += 1
	for i in mini(n, 30): recent += samples[n-1-i]
	var fps := 1000.0 * mini(n, 30) / recent
	var low := "%.1f" % (1000.0 * worst / tail) if n >= 100 else "…"
	var gpu := _timing(gpu_times[-1])
	var cpu := _timing(cpu_times[-1])
	headline.text = "%.1f FPS      1%% low   %s      p95   %.2f ms" % [fps, low, ordered[ceili(n*.95)-1]]
	overlay.text = "%.0f FPS   ·   1%% low %s   ·   GPU %s" % [fps, low, gpu]
	if undo.is_valid(): overlay.text += "   |   " + TESTS[picker.selected]
	if not is_visible_in_tree(): return
	if undo.is_valid():
		comparison.text = "Baseline p95   %.2f ms   ·   GPU %.2f ms   ·   Frame change %+.2f ms" % [reference,reference_gpu,_percentile(samples)-reference] if reference > 0 else "Restore and collect 30 frames for a baseline."
	var capacity := 0
	var active := 0
	var wakes := get_tree().get_nodes_in_group(&"oasis_selection_wakes")
	for wake in wakes:
		capacity += wake.amount
		if wake.emitting: active += 1
	details.text = "%d / %d frames over 16.67 ms      Worst   %.2f ms\n" % [late, n, ordered[-1]]
	details.text += "Viewport now      CPU   %s      GPU   %s\n" % [cpu, gpu]
	details.text += "Viewport p95       CPU   %s      GPU   %s\n" % [_p95(cpu_times), _p95(gpu_times)]
	details.text += "Draw calls   %d      Resolution   %d × %d\n" % [Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), get_window().size.x, get_window().size.y]
	details.text += "Selection sand      %d / %d emitters active      %d slots" % [active, wakes.size(), capacity]
	graph.queue_redraw()

func _percentile(history: PackedFloat64Array) -> float:
	var sorted := history.duplicate()
	sorted.sort()
	return sorted[ceili(sorted.size() * .95)-1]

func _p95(history: PackedFloat64Array) -> String:
	return _timing(_percentile(history))

func _timing(ms: float) -> String:
	return "%.2f ms" % ms if ms > 0 else "n/a"

func _plot() -> void:
	var s := graph.size
	graph.draw_rect(Rect2(Vector2.ZERO,s), Color("100e0b"))
	var width := (s.x - 76) / WINDOW
	for i in samples.size():
		var h := minf(samples[i] / (BUDGET*3), 1) * s.y
		graph.draw_rect(Rect2(1 + width*(WINDOW-samples.size()+i), s.y-h, maxf(width,1), h), Color("ff795d") if samples[i] > BUDGET else Color("77bbb1"))
	for i in [1,2]:
		var y: float = s.y * (1.0 - i / 3.0)
		graph.draw_line(Vector2(0,y), Vector2(s.x-72,y),Color("ebcd8b99"))
		graph.draw_string(get_theme_default_font(),Vector2(s.x-69,y+5),"%.2f ms" % (BUDGET*i),HORIZONTAL_ALIGNMENT_LEFT,-1,13,Color("ebcd8b"))
