extends "res://map_lab/sandbox_session.gd"

# Only test battles borrow the board. A live preview borrows the replay clock.
const Rules = preload("res://map_rules.gd")
const UNITS := ["Drifter", "Sellsword", "Recruiter", "Man-at-arms", "Shieldbreaker", "Fencer", "Warden", "Challenger"]
const GEAR := ["None", "Heirloom Blade", "Battle Axe", "Buckler", "Zweihander"]
const SPEEDS := [0.1, 0.25, 0.5, 1.0, 2.0]
const STEP := 1.0 / 60.0

# Start a real combat with existing wound cubes. Leave at least one health
# so that the two units reach the strike, even with a small printed power.
class PreviewCombat extends "res://map/battle_effects.gd":
	func _unit(entry, p):
		var unit = super._unit(entry,p)
		unit.dmg = clampi(entry.get("wounds",0),0,maxi(0,_power(unit)-1))
		return unit

var _host
var _view
var _index := -1
var _last := {}
var _last_site := 1
var _playing := false
var _time := 0.0
var _inputs := {}
var _frames: OptionButton
var _loop: CheckButton
var _speed: OptionButton
var _isolate: OptionButton
var _back: Button
var _status: Label
var _clock: Label
var timeline: HSlider

func setup(s) -> void:
	_host = s
	var tuning = s.hover_preview.tuning
	var rows: GridContainer = tuning.attack_rows
	tuning._button(rows,"Test duel",start.bind(s),"primary")
	tuning._button(rows,"Current / last",replay.bind(s))
	_back = tuning._button(rows,"Back to match",restore.bind(s))
	_back.disabled = true
	_status = tuning._label(rows,"Choose a source",tuning.HUD.BRASS)
	_frames = _options(rows,[])
	_frames.item_selected.connect(_select)
	_loop = CheckButton.new()
	_loop.text = "Loop"
	_loop.button_pressed = true
	rows.add_child(_loop)
	_clock = tuning._label(rows,"0 ms")
	timeline = HSlider.new()
	timeline.tooltip_text = "Drag to scrub through the test attack and inspect the moment of contact."
	timeline.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	timeline.step = 0.001
	timeline.max_value = 0
	timeline.value_changed.connect(_scrub)
	rows.add_child(timeline)
	_speed = _options(rows,["0.1×","0.25×","0.5×","1×","2×"])
	_speed.select(3)
	tuning._button(rows,"Play",play)
	tuning._button(rows,"Pause",pause)
	var steps := HBoxContainer.new()
	rows.add_child(steps)
	tuning._button(steps,"−1f",_advance.bind(-STEP))
	tuning._button(steps,"+1f",_advance.bind(STEP))
	tuning._label(rows,"Preview FX")
	_isolate = _options(rows,["All","Camera","Sand","Dust","Skid"])
	_isolate.item_selected.connect(func(_slot):
		if is_instance_valid(_view):
			_view.preview_effect = _isolate.get_item_text(_slot)
			_refresh())
	tuning._button(rows,"Replay FX",_replay_fx)
	rows = tuning.duel_rows
	for title in ["","You","Rival"]: tuning._label(rows,title,tuning.HUD.BRASS)
	for key in ["Unit","Might","Wounds","Shields","Gear"]:
		tuning._label(rows,key)
		_inputs[key] = []
		for seat in 2:
			if key in ["Unit","Gear"]:
				var option := _options(rows,UNITS if key == "Unit" else GEAR)
				if key == "Unit": option.select(1+seat)
				_inputs[key].append(option)
			else:
				var amount := SpinBox.new()
				amount.max_value = 6
				amount.value = 1 if key == "Might" and seat == 0 else 0
				if key == "Wounds": amount.tooltip_text = "Capped at power minus one."
				rows.add_child(amount)
				_inputs[key].append(amount)
	tuning.attack_changed.connect(_refresh)
	s.tree_exiting.connect(pause)

func _options(parent: Control, choices: Array) -> OptionButton:
	var option := OptionButton.new()
	for title in choices: option.add_item(title)
	parent.add_child(option)
	return option

# Archive a completed public replay only on Return. While still in battle
# the picker can visit only attacks the viewer has reached.
func remember(s, state: Dictionary) -> void:
	if not timeline or active() or s.battle_lab.active(): return
	var view = s.confirmation.playback
	var site: int = s.rules.state.battle.at
	view.proceed.connect(func():
		if view.step == view.frames.size()-1:
			_last = state.duplicate(true)
			_last_site = site
	, CONNECT_ONE_SHOT)

func _available(s) -> bool:
	var dragging: bool = s.get_viewport().gui_is_dragging() or is_instance_valid(s.drag_mesh) or is_instance_valid(s.table.map_drag_card)
	var inspecting: bool = is_instance_valid(s.board_fan) or is_instance_valid(s.modal) or s.focused_field >= 0
	if not s.on_map or s.resolving_motion or s.placing_order or s.pending_ai or dragging or inspecting:
		_status.text = "Finish action"
		return false
	if active(): return true
	if s.shop_lab.active() or s.battle_lab.active():
		_status.text = "Exit other test"
		return false
	if s.rules.state.active != 0 or s.rules.state.phase not in ["draft","planning","resolve"]:
		_status.text = "Wait for turn"
		return false
	return true

func start(s) -> void:
	if not _available(s): return
	var game := Rules.new(10,42,false)
	var formations := [[],[]]
	for seat in 2:
		var gear: int = _inputs.Gear[seat].selected
		formations[seat].append({"name":UNITS[_inputs.Unit[seat].selected],"map_id":seat+1,
			"arm":int(_inputs.Might[seat].value),"sh":int(_inputs.Shields[seat].value),
			"gear":GEAR[gear] if gear else "","wounds":int(_inputs.Wounds[seat].value)})
	var state := {"map_mode":true, "first":0, "round":1, "raid":false, "raid_attacker":0,
		"players":[{"caravan":{}},{"caravan":{}}],"labels":Rules.SEATS,"scores":[0,0],
		"phase":"battle","battlefield":game.state.board.location_name(1)}
	state.battle = PreviewCombat.new().resolve(state,formations,game.state.combat)
	_launch(s,game,state,1,"Test duel")

func replay(s) -> void:
	if not active() and s.rules.state.phase == "battle":
		var view = s.confirmation.playback
		if not is_instance_valid(view) or view.entrance_active or s.resolving_motion:
			_status.text = "Wait for cards"
			return
		if is_instance_valid(_view): _stop()
		_bind(view,view.step,"Live battle")
		return
	if _last.is_empty():
		_status.text = "No past battle"
		return
	if _available(s): _launch(s,Rules.new(10,42,false),_last.duplicate(true),_last_site,"Last battle")

func _launch(s, game, state: Dictionary, site: int, title: String) -> void:
	if active():
		_stop()
		s.battle_transition._zoom(0.0,s)
		s.clear()
	suspend(s,game)
	game.state.phase = "battle"
	game.state.battle = {"at":site,"attacker":state.raid_attacker,"armies":[[],[]]}
	s.render(true)
	s._playback(state)
	_bind(s.confirmation.playback,state.battle.frames.size()-1,title)

func _bind(view, through: int, title: String) -> void:
	_frames.clear()
	var first := -1
	for i in range(1,through+1):
		var frame: Dictionary = view.frames[i]
		if frame.kind not in ["Fight","Casualties"] and view.Tokens.diff(view.frames[i-1],frame).is_empty(): continue
		if frame.kind == "Fight" and first == -1: first = _frames.item_count
		_frames.add_item("%d · %s" % [i+1,frame.kind],i)
	if not _frames.item_count:
		_status.text = "No hit yet"
		_back.disabled = not active()
		return
	_view = view
	_view.preview_effect = _isolate.get_item_text(_isolate.selected)
	_back.disabled = false
	_status.text = title
	_frames.select(maxi(first,0) if active() else _frames.item_count-1)
	_select(_frames.selected)
	play()

func _replay_fx() -> void:
	if not is_instance_valid(_view): start(_host)
	if not is_instance_valid(_view): return
	pause()
	var lead: float = _view._impact_time(_view.frames[_index])-0.06
	if _isolate.selected == 4 and _view.attack: lead = _view.attack.rebound
	seek(maxf(0,lead))
	play()

func _select(slot: int) -> void:
	if not is_instance_valid(_view): return
	_index = _frames.get_item_id(slot)
	_update_duration()
	seek(0.0)

func _update_duration() -> void:
	# Range can emit value_changed when a shorter clip clamps the thumb.
	# This is a timing edit, not a manual scrub that should pause playback.
	timeline.set_block_signals(true)
	timeline.max_value = _view.preview_duration(_index)
	timeline.set_block_signals(false)

func seek(seconds: float) -> void:
	if not is_instance_valid(_view): return
	_time = clampf(seconds,0.0,timeline.max_value)
	_view.preview_seek(_index,_time)
	timeline.set_value_no_signal(_time)
	_clock.text = "%d ms" % roundi(_time*1000.0)

func _refresh() -> void:
	if not is_instance_valid(_view): return
	_view.preview_refresh()
	_update_duration()
	if _time > timeline.max_value: seek(timeline.max_value)

func _scrub(value: float) -> void:
	pause()
	seek(value)

func _advance(delta: float) -> void:
	_scrub(_time+delta)

func play() -> void:
	if not is_instance_valid(_view) or _playing: return
	if _time >= timeline.max_value: seek(0.0)
	_playing = true
	_host.get_tree().process_frame.connect(_process)

func pause() -> void:
	if not _playing: return
	_playing = false
	_host.get_tree().process_frame.disconnect(_process)

func _process() -> void:
	# SceneTree still emits process_frame while the screenshot editor is open.
	if not _host.can_process(): return
	_tick(_host.get_process_delta_time())

func _tick(delta: float) -> void:
	if not is_instance_valid(_view) or _view != _host.confirmation.playback:
		_stop()
		return
	var next := _time + delta * float(SPEEDS[_speed.selected])
	if next >= timeline.max_value:
		if _loop.button_pressed and timeline.max_value > 0.0:
			next = fmod(next,timeline.max_value)
		else: pause()
	seek(next)

func _stop() -> void:
	pause()
	if is_instance_valid(_view) and _view.is_inside_tree(): _view.preview_end()
	_view = null
	_index = -1
	_frames.clear()
	_back.disabled = true
	_status.text = "Choose a source"

func restore(s) -> void:
	if s.resolving_motion: return
	_stop()
	if not active(): return
	s.resolving_motion = true
	await s.battle_transition.release(s)
	if not is_instance_valid(s) or not s.is_inside_tree(): return
	s.resolving_motion = false
	resume(s)
