extends "res://map_lab/sandbox_session.gd"

const STAGES := ["paper","rugs","deal","flip","bell","tray","supports","draw"]
const LABELS := ["Map","Rugs","Deal fields","Flip fields","Bell","Market","Supports","Draft"]
const GROUPS := {
	"Timeline":["zoom","overlap","deck_delay_ms"],
	"Parchment":["paper_drop_ms","paper_drop_height","paper_bounce","paper_hold_ms","paper_ms","curl","wave"],
	"Rugs":["rugs_drop_ms","rugs_height","rugs_bounce","rugs_hold_ms","rugs_ms","rugs_curl","rugs_wave"],
	"Parchment dust":["dust","dust_ms","dust_size","dust_spread","dust_count","dust_warmth"],
	"Rug dust":["rugs_dust","rug_puff_ms","rug_puff_size","rug_puff_spread","rug_puff_count","rug_puff_warmth"],
	"Battlefield deck":["deck_side","deck_enter_ms","deck_pause_ms","deck_height","deck_tilt","deck_stride","deck_exit_ms"],
	"Deal and landing":["deal_ms","deal_gap_ms","deal_height","deal_spin","deal_land_angle","deal_land_ms","deal_bounce","deal_skid","deal_friction"],
	"Battlefield flip":["flip_pause_ms","flip_ms","flip_gap_ms","flip_lift"],
	"Bowl physics":["bowl_rigid","bowl_click_flick","bowl_click_cap","bowl_travel","bowl_tilt","bowl_lean","coin_gravity","coin_bounce","bowl_response","bowl_rock","bowl_grip","bowl_damping","bowl_drag","bowl_return"],
	"Rigid coin settling":["bowl_settle_delay","bowl_settle_drag","bowl_settle_speed","bowl_settle_timeout"],
	"Bowls and Water":["bowl_size","bowl_land_ms","bowl_lift","bowl_shake","bowl_flick","coin_height","coin_spin","coin_gap_ms","coin_fade_ms"],
	"Bell":["bell_ms","bell_size","bell_lift","rock"],
	"Market and draft":["tray_ms","tray_lift","supports_ms","support_gap","draw_ms","draw_gap","draft_lip","draft_retreat_ms"]
}
const OPTIONS := {
	"bell_ms":["Bell ms",150,4000,10,"Time for the bell to move in from the right and stop rocking."],
	"tray_ms":["Market ms",150,4000,10,"Time for the loaded tray to glide into place before the draft."],
	"supports_ms":["Supports ms",150,4000,10,"Time to deal the whole support row. Increase to slow the deal, including the gaps."],
	"draw_ms":["Draft ms",150,4000,10,"Time to draw all four draft choices. A longer tray retreat can extend this stage."],
	"draft_lip":["Tray visible fraction",0,0.3,0.01,"Fraction of the tray visible after the draft deal. Lower it to uncover more of the rival Base."],
	"draft_retreat_ms":["Tray retreat ms",100,2000,10,"Time for the tray to recede once the fourth draft card leaves. Longer keeps it in view."],
	"coin_fade_ms":["Coin fade ms",0,400,5,"Time for a released coin to become fully visible. Zero shows it immediately."],
	"rug_puff_ms":["Lifetime ms",60,1200,10,"Time for the landing dust to fade. The smaller puff at full extension lasts at most 350 ms."],
	"rug_puff_size":["Wisp size",0.1,3,0.05,"Increase to make each wisp along the landing roll wider."],
	"rug_puff_spread":["Travel",0,3,0.05,"Increase to send dust farther from the spot where the rug lands."],
	"rug_puff_count":["Wisps",1,320,1,"Number of wisps per landing. Higher values make the puff denser."],
	"rug_puff_warmth":["Warmth",0,1,0.05,"Slide from pale chalk at 0 to warm sand at 1."],
	"paper_ms":["Unroll ms",200,5000,10,"Time for both sides to unroll together and settle. Increase for a slower opening."],
	"paper_drop_ms":["Drop ms",70,2000,10,"Fall time before the parchment touches the table."],
	"paper_drop_height":["Drop height",0,4,0.05,"Raise the starting point of the parchment. At a fixed drop time it falls faster."],
	"paper_bounce":["Bounce",0,0.4,0.005,"Height of the first rebound when the parchment hits the table. Zero removes it."],
	"paper_hold_ms":["Rest ms",0,1500,10,"Pause after landing before both rolls start moving apart."],
	"rugs_ms":["Unroll ms",200,5000,10,"Time for both rugs to unfurl together. Increase to slow the rolls."],
	"rugs_drop_ms":["Drop ms",70,2000,10,"Fall time before both rugs touch the parchment."],
	"rugs_height":["Drop height",0,4,0.05,"Raise the starting point of both rugs. At a fixed drop time they fall faster."],
	"rugs_bounce":["Bounce",0,0.4,0.005,"Height of the first bounce on the parchment. Zero keeps the rugs down."],
	"rugs_hold_ms":["Rest ms",0,1500,10,"Pause after the rugs land before the cloth starts to unroll."],
	"rugs_curl":["Roll radius",0,2,0.05,"Increase to make the rolled fabric thicker during the opening."],
	"rugs_wave":["Ripple",0,2,0.05,"Increase to make the travelling fold in each rug more pronounced."],
	"rugs_dust":["Rug dust opacity",0,2,0.05,"Opacity of the cloth landing puffs. Zero hides rug dust."],
	"dust_ms":["Lifetime ms",80,2500,10,"Time for landing dust to fade. The smaller puff as the paper finishes lasts at most 350 ms."],
	"dust_size":["Cloud size",0.1,3,0.05,"Increase to make each dust wisp wider as the parchment lands."],
	"dust_spread":["Travel",0,3,0.05,"Increase to send paper dust farther across the wood."],
	"dust_count":["Cloud particles",1,320,1,"Number of particles in the paper landing puff. The final puff uses half as many."],
	"dust_warmth":["Warmth",0,1,0.05,"Slide from pale chalk at 0 to warm sand at 1."],
	"deck_delay_ms":["Deck offset ms",0,2400,10,"Delay from the start of the rug drop to the deck entrance. Zero starts them together."],
	"deck_side":["Deck side (0 L / 1 R)",0,1,1,"Choose the near left corner at 0 or near right at 1. The farthest battlefield is dealt first."],
	"deck_enter_ms":["Enter ms",100,3200,10,"Time for the deck to travel from the near edge to its dealing position."],
	"deck_pause_ms":["Pause ms",0,2000,10,"Pause between the deck arriving and the first battlefield leaving the stack."],
	"deck_height":["Elevation",0.3,2.5,0.01,"Raise the deck and the starting point of each battlefield flight above the map."],
	"deck_tilt":["Tilt °",0,18,0.5,"Angle of the raised deck toward the fields. Zero holds it level."],
	"deck_stride":["Advance per deal",0,0.3,0.01,"Distance the deck moves toward the fields between throws. Requires a gap between deals."],
	"deck_exit_ms":["Exit ms",100,3200,10,"Time for the deck to leave during the flips. A slow exit can extend this stage."],
	"deal_ms":["Flight ms",100,3000,10,"Time from each card leaving the deck to first contact with the map."],
	"deal_gap_ms":["Stagger ms",0,2000,10,"Delay between throws. Zero launches all three fields together."],
	"deal_spin":["Turn °",0,25,0.5,"Maximum sideways turn during flight. Each battlefield straightens before landing."],
	"deal_land_angle":["Edge angle °",0,24,0.5,"Tilt at first contact. Increase to lift the trailing edge before the card slaps flat."],
	"deal_land_ms":["Settle ms",40,1500,10,"Time from first contact to rest. Increase to slow the slap and skid."],
	"deal_bounce":["Bounce",0,0.25,0.005,"Height of the rebound after each battlefield falls flat. Zero removes the bounce."],
	"deal_skid":["Skid distance",0,0.6,0.01,"Increase to touch down farther short of the final slot and slide the rest of the way."],
	"deal_friction":["Skid friction",1,6,0.1,"Higher values brake sooner over the same distance."],
	"flip_pause_ms":["Hold facedown ms",0,2500,10,"Pause after all three battlefields settle face down before the first reveal."],
	"flip_ms":["Flip ms",120,3000,10,"Time for each battlefield to turn face up. Longer values slow the turn."],
	"flip_gap_ms":["Stagger ms",0,1500,10,"Delay between reveals from left to right. Zero turns all three together."],
	"flip_lift":["Extra height",0,1.5,0.01,"Extra clearance as the card turns. Zero still leaves room for the flip."],
	"bowl_size":["Bowl diameter",80,145,1,"Bowl diameter in pixels at 1600 x 900. The rug and nearby orders limit the final size."],
	"bowl_land_ms":["Place bowls ms",180,1500,10,"Time for both empty bowls to enter and touch the cloth. Coins follow the landing."],
	"bowl_lift":["Bowl lift",0.2,3,0.05,"Starting height of each bowl above its resting position on the rug."],
	"bowl_shake":["Bowl shake",0,2,0.05,"Strength of clicks and the classic drag kick. Zero disables clicks and drags in both modes."],
	"bowl_click_flick":["Rigid · click flick",0,2,0.05,"A click flicks the bowl up and sideways. Raise this for a faster flick or set it to zero for drag only."],
	"bowl_click_cap":["Max flick force",0,12,0.25,"Limits the combined speed after each click in rigid mode, in bowl diameters per second. Higher values let repeated clicks build more momentum. Zero disables clicks and keeps dragging."],
	"bowl_travel":["Drag travel",0.05,0.25,0.01,"How far the bowl can move from home. Higher values allow a wider sweep."],
	"bowl_tilt":["Max tilt (degrees)",0,15,0.5,"Limits how far the rim can tip during a drag. Zero keeps the bowl level."],
	"bowl_lean":["Held tilt",0,1,0.05,"Fraction of the tilt retained when you hold the bowl off center. Zero levels it out. One keeps the full lean at maximum travel."],
	"bowl_flick":["Flick lift (classic)",0,2,0.05,"In classic mode, raise this to toss coins higher when you reverse direction."],
	"bowl_rigid":["Rigid body coins",0,1,1,"Experiment with Godot collisions when dragging a settled bowl. Switch off to compare the classic simulation. Opening and payment stay unchanged."],
	"bowl_response":["Rigid · response",0.5,1.5,0.05,"Higher values make the bowl catch up to your hand faster. Lower values give it more weight."],
	"bowl_rock":["Rigid · release rock",0,1,0.05,"How far the bowl rocks past level after release. Lower this for a steadier return."],
	"bowl_grip":["Rigid · friction",0,1,0.05,"Raise for more grip between the coins and the bowl. Lower for more sliding."],
	"bowl_damping":["Rigid · spin damping",0,5,0.1,"Higher values slow down spinning and tumbling faster."],
	"bowl_drag":["Rigid · air drag",0,2,0.05,"Higher values slow coin travel in the air and shorten slides."],
	"bowl_return":["Rigid · rim assist",0.1,2,0.05,"Steer escaping coins back into the bowl. Higher values curve the flight inward more strongly."],
	"bowl_settle_delay":["Settle delay (s)",0,1,0.01,"Seconds of slow contact before rigid coins start slowing down more quickly. Raise this to let them wobble longer."],
	"bowl_settle_drag":["Settle damping",0,60,1,"How strongly repeated contact slows sliding and spinning in rigid mode. Raise this to stop lingering motion. Zero removes the extra damping."],
	"bowl_settle_speed":["Rest speed",0.02,0.6,0.01,"Speed below which touching rigid coins can settle, in bowl diameters per second. Higher values let faster coins qualify."],
	"bowl_settle_timeout":["Settle limit (s)",1,6,0.1,"Seconds after the bowl stops before resting poses lock. Airborne coins still get time to land. Lower this to end persistent wobbling sooner."],
	"bell_size":["Bell size %",45,155,1,"Resize the brass bell on the board and during its entrance. The action label stays readable and moves below the rim."],
	"bell_lift":["Bell lift",0,1.5,0.05,"Raise the bell's arrival arc. One unit equals one bell diameter."],
	"coin_height":["Coin height",0.3,2.4,0.01,"Drop height in bowl diameters. Higher coins fall farther during the opening and Produce."],
	"coin_gravity":["Coin gravity",5,40,0.5,"Downward acceleration in bowl diameters per second squared. Increase for a quicker drop."],
	"coin_bounce":["Coin bounce",0,0.58,0.01,"Fraction of impact speed kept after contact. Higher values make coins rebound more."],
	"coin_spin":["Coin tumble",0,2.5,0.05,"Increase for more spin during ordinary drops and classic tosses. Rigid body tosses use spin damping instead."],
	"coin_gap_ms":["Coin gap ms",20,600,10,"Delay between coin drops into the same bowl. Increase to space out the impacts."],
	"overlap":["Overlap %",0,40,1,"How much earlier the tray and support deal start during the previous stage. Zero plays them in sequence."],
	"zoom":["Pull back %",0,18,1,"Extra camera distance at the start. Higher values show more wood before the camera moves in."],
	"curl":["Roll radius",0,2,0.05,"Increase to make each parchment roll thicker while it unfurls."],
	"wave":["Ripple",0,2,0.05,"Increase to raise the ripples moving along the free edges of the paper."],
	"dust":["Paper dust opacity",0,2,0.05,"Opacity of parchment dust at landing and full extension. Zero hides both puffs."],
	"deal_height":["Deal lift",0,2,0.05,"Increase to send battlefield cards over the map in a higher arc."],
	"rock":["Bell rock °",0,16,0.5,"Maximum tilt as the bell arrives and rocks to a stop. Zero keeps it upright."],
	"tray_lift":["Tray lift",0,2,0.05,"Increase to carry the loaded tray higher during its entrance."],
	"support_gap":["Support gap",0,0.25,0.01,"Fraction of the support deal between starts. A value of 0.2 spaces starts by 20% of the deal time."],
	"draw_gap":["Draft gap",0.12,0.25,0.01,"Fraction of draft time between cards. Increasing the gap leaves less time for each flight."]
}
var running := false
var playing := false
var elapsed := 0.0
var start := 0.0
var end := 0.0
var camera_home: Vector3
var bowls := {}
var roll := preload("res://map/opening_roll.gd").new()
var deal := preload("res://map/opening_deal.gd").new()
var timeline: HSlider
var focus: OptionButton
var speed: OptionButton
var clock: Label
var cfg: Dictionary
var spans := []
var water_start := 0.0
var size_at_start := 0.0

func controls(s) -> void:
	var t = s.hover_preview.tuning
	var page := VBoxContainer.new()
	page.name = "Opening"
	t.pages.add_child(page)
	# Playback stays visible when the long settings list is scrolled.
	var rows: GridContainer = t._grid(page)
	focus = OptionButton.new()
	focus.tooltip_text = "Choose the whole opening or one stage, then press Replay to start there."
	rows.add_child(focus)
	focus.add_item("Full opening")
	for title in LABELS: focus.add_item(title)
	focus.add_item("Bowls + water")
	t._button(rows,"Replay",preview.bind(s),"primary").tooltip_text = "Replay the selected stage from the start using the current settings. Start from planning or draft."
	t._button(rows,"Exit",finish.bind(s)).tooltip_text = "Close the opening preview and return to the match."
	speed = OptionButton.new()
	for rate in ["0.25×","0.5×","1×","2×"]: speed.add_item(rate)
	speed.select(2)
	speed.tooltip_text = "Change preview speed only. At 0.25x, one second of animation takes four seconds."
	rows.add_child(speed)
	t._button(rows,"Play / pause",func():
		if not running: preview(s)
		elif elapsed >= end: preview(s)
		else: playing = not playing).tooltip_text = "Start the preview, pause on a detail or continue from the current position."
	clock = t._label(rows,"0 ms")
	t._button(rows,"−1 frame",_step.bind(s,-1)).tooltip_text = "Pause and move back 1/60 second in the selected stage."
	timeline = HSlider.new()
	timeline.tooltip_text = "Drag to pause and inspect any point in the selected stage. The clock shows elapsed milliseconds."
	timeline.max_value = 1
	timeline.step = 0.001
	timeline.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows.add_child(timeline)
	timeline.value_changed.connect(func(value):
		if not running: preview(s)
		if running:
			playing = false
			seek(s,lerpf(start,end,value)))
	t._button(rows,"+1 frame",_step.bind(s,1)).tooltip_text = "Pause and move forward 1/60 second in the selected stage."
	var scroll: ScrollContainer = t._scroll(page,"Sections")
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var groups := VBoxContainer.new()
	groups.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(groups)
	for title in GROUPS:
		var grid: GridContainer = t._fold(groups,title)
		grid.get_parent().folded = title != "Timeline"
		for key in GROUPS[title]:
			_slider(s,t,grid,key,OPTIONS[key])

func _step(s,direction: int) -> void:
	if not running: preview(s)
	if running:
		playing = false
		seek(s,elapsed+direction/60.0)

func _slider(s,t,rows: GridContainer,key: String,spec: Array) -> void:
	var caption = t._label(rows,spec[0])
	if key == "bowl_rigid":
		var toggle := CheckButton.new()
		toggle.button_pressed = t.opening[key] >= .5
		rows.add_child(toggle)
		t._sliders[key] = toggle
		var mode = t._label(rows,"Rigid" if toggle.button_pressed else "Classic",t.HUD.BRASS)
		for part in [caption,toggle,mode]:
			part.mouse_filter = Control.MOUSE_FILTER_STOP
			part.tooltip_text = spec[4]
		toggle.toggled.connect(func(enabled):
			t.opening[key] = float(int(enabled))
			mode.text = "Rigid" if enabled else "Classic"
			for bowl in s.tabletop.bowls.values():
				if not bowl.manual: bowl.cancel_drag())
		return
	var slider := HSlider.new()
	slider.min_value = spec[1]
	slider.max_value = spec[2]
	slider.step = spec[3]
	slider.scrollable = false
	slider.value = t.opening[key]
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows.add_child(slider)
	t._sliders[key] = slider
	var label = t._label(rows,str(slider.value),t.HUD.BRASS)
	for part in [caption,slider,label]:
		part.mouse_filter = Control.MOUSE_FILTER_STOP
		part.tooltip_text = spec[4]
	slider.value_changed.connect(func(value):
		t.opening[key] = snappedf(value,0.001)
		label.text = String.num(value,3)
		if key == "bell_size" and not running and is_instance_valid(s.table_bell.button):
			s.table_bell._place(s)
		if running:
			var pct := inverse_lerp(start,end,elapsed)
			_schedule()
			seek(s,lerpf(start,end,pct)))

func preview(s) -> void:
	if running:
		_schedule()
		seek(s,start)
		playing = true
		return
	if not s.on_map or s.resolving_motion or s.placing_order or s.pending_ai or s.rules.state.active != 0 or s.rules.state.phase not in ["planning","draft"] or is_instance_valid(s.modal) or s.get_viewport().gui_is_dragging() or s.focused_field >= 0 or is_instance_valid(s.board_fan) or is_instance_valid(s.drag_mesh):
		clock.text = "Use planning"
		return
	suspend(s,s.Rules.new(10,719))
	s.render(true)
	begin(s)

func _schedule() -> void:
	spans.clear()
	# Schedule by contact time. Scrubbing back and forth never creates a new tween.
	var paper: float = (cfg.paper_drop_ms + cfg.paper_hold_ms + cfg.paper_ms)*0.001
	var rugs: float = (cfg.rugs_drop_ms + cfg.rugs_hold_ms + cfg.rugs_ms)*0.001
	var arrival: float = paper + cfg.deck_delay_ms*0.001
	var land: float = (cfg.deck_enter_ms + cfg.deck_pause_ms + cfg.deal_ms + 2*cfg.deal_gap_ms + cfg.deal_land_ms + cfg.flip_pause_ms)*0.001
	var reveal: float = maxf(cfg.deck_exit_ms,cfg.flip_ms+2*cfg.flip_gap_ms)*0.001
	spans.append(Vector2(0,paper))
	spans.append(Vector2(paper,rugs))
	spans.append(Vector2(arrival,land))
	spans.append(Vector2(arrival+land,reveal))
	var at := maxf(paper+rugs,arrival+land+reveal)
	water_start = at
	for name in ["bell","tray","supports","draw"]:
		var duration: float = cfg[name+"_ms"]*0.001
		if name == "draw":
			duration = maxf(duration,duration*cfg.draw_gap*3.0+cfg.draft_retreat_ms*0.001)
		if name in ["tray","supports"]:
			at -= minf(spans.back().y,duration)*cfg.overlap*0.01
		spans.append(Vector2(at,duration))
		at += duration
	var water_end: float = water_start + (cfg.bowl_land_ms+cfg.coin_gap_ms)*0.001 + sqrt(2.0*cfg.coin_height/cfg.coin_gravity) + 0.95
	at = maxf(at,water_end)
	var idx := focus.selected-1 if active() else -1
	if idx == STAGES.size():
		start = water_start
		end = water_end
		return
	start = spans[idx].x if idx >= 0 else 0.0
	end = start+spans[idx].y if idx >= 0 else at

func begin(s) -> void:
	cfg = s.hover_preview.tuning.opening
	running = true
	playing = true
	s.resolving_motion = true
	s.content.hide()
	s.table._show_hover(null)
	camera_home = s.table.cam.position
	bowls.clear()
	size_at_start = cfg.bowl_size
	for bowl in s.tabletop.bowls.values():
		bowl.cancel_drag()
		bowls[bowl] = bowl.transform
		bowl.start_opening()
	roll.setup(s)
	deal.setup(s)
	s.merchant.opening_setup(s)
	_schedule()
	seek(s,start)

func seek(s,seconds: float) -> void:
	elapsed = clampf(seconds,start,end)
	var p := []
	for span in spans: p.append(clampf((elapsed-span.x)/span.y,0,1))
	var camera = s.table.cam
	camera.position = camera_home + camera.basis.z*camera_home.length()*cfg.zoom*0.01*(1.0-smoothstep(0,spans[5].x,elapsed))
	roll.sample(elapsed,elapsed-spans[1].x,cfg)
	var since_rugs := elapsed-water_start
	var land_time: float = cfg.bowl_land_ms*0.001
	var t := clampf(since_rugs/land_time,0.0,1.0)
	# Enter at full size, rock briefly as the metal foot meets the rug.
	var lift: float = cfg.bowl_lift*(1.0-t*t)
	var settle := maxf(0.0,since_rugs-land_time)
	for bowl in bowls:
		var home: Transform3D = bowls[bowl]
		home.basis = home.basis.scaled(Vector3.ONE*(cfg.bowl_size/size_at_start))
		# Start just beyond each player's screen edge, including when zoomed out.
		var seat: int = s.tabletop.bowls.find_key(bowl)
		var edge: float = s.rendered_size.y if seat == 0 else 0.0
		var start_z: float = s.table._project(Vector2(0,edge),home.origin.y+cfg.bowl_lift).z
		start_z += home.basis.z.length() * (1.0 if seat == 0 else -1.0)
		home.origin.z = lerpf(start_z,home.origin.z,1.0-pow(1.0-t,2.5))
		bowl.visible = since_rugs > 0
		bowl.place(home,lift)
		bowl.rotation.z = 0.08*(1.0-t) + 0.07*sin(32.0*settle)*exp(-13.0*settle)
		bowl.sample_water(since_rugs-land_time-0.12)
	deal.sample((elapsed-spans[2].x)*1000.0,(elapsed-spans[3].x)*1000.0,p[4],cfg)
	s.merchant.opening_sample(p[5],p[6],p[7],cfg)
	if timeline:
		timeline.set_value_no_signal(inverse_lerp(start,end,elapsed))
		clock.text = "%d ms" % roundi((elapsed-start)*1000)

func tick(s,delta: float) -> void:
	if s.rendered_size != s.get_viewport_rect().size:
		finish(s)
		return
	if not playing: return
	var rate: float = [0.25,0.5,1.0,2.0][speed.selected] if active() else 1.0
	seek(s,elapsed+delta*rate)
	if elapsed >= end:
		playing = false
		if not active(): finish(s)

func finish(s) -> void:
	if not running: return
	running = false
	playing = false
	s.table.cam.position = camera_home
	roll.clear()
	deal.clear()
	s.merchant.opening_clear()
	for bowl in bowls:
		bowl.transform = bowls[bowl]
		bowl.end_opening()
	bowls.clear()
	s.content.show()
	s.resolving_motion = false
	if active(): resume(s)
	elif s.rendered_size != s.get_viewport_rect().size: s.render()
	else: s._continue_map()

