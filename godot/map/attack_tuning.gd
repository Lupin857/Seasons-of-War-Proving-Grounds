extends RefCounted

# Attack owns a separate set of controls. Keys such as lift and return_ms
# also exist in Card Motion and must never update a different tab.
# Each entry holds a caption, minimum, maximum, step, unit and help.
# A caption by itself selects a switch stored as 0 or 1 in the numeric preset.
const GROUPS := {
	"Windup":{
		"windup_on":["Windup"],
		"windup_ms":["Duration",0,600,5," ms","Time spent drawing both cards back before they rush forward."],
		"pull":["Pull back",0,50,1,"%","Distance back as a percentage of card length."],
		"lift":["Lift",0,35,1,"%","Height above the table as a percentage of card length."],
		"pitch_on":["Pitch"],
		"pitch":["Windup pitch",0,30,1," deg","Raise the rear edge as the card pulls back. Larger angles show more of the underside."],
		"yaw":["Yaw variation",0,25,1," deg","Turn the card slightly left or right on the tabletop as it pulls back."],
		"roll":["Roll variation",0,25,1," deg","Lift one long side of the card during windup, like a hand gripping one corner."]
	},
	"Lunge":{
		"lunge_ms":["Duration",20,600,5," ms","Time from the end of windup until the two cards meet. Shorter feels faster."],
		"lunge_lift":["Lift",0,40,1,"%","Extra height at impact as a percentage of card length. Both cards meet at the same height."],
		"acceleration":["Acceleration",0.5,6,0.1,"","Higher values concentrate speed near contact."],
		"contact_pitch":["Contact pitch",0,30,1," deg","Rear-edge tilt at impact. Set to zero to flatten the cards just before they meet."],
		"clearance":["Edge clearance",0,35,1,"%","Gap between striking edges as a percentage of card length."],
		"hold_ms":["Base hit-stop",0,400,5," ms","Both cards stop at contact. New damage cubes wait while dust and shake continue."],
		"hold_bonus_ms":["Heavy hit bonus",0,300,5," ms","Maximum extra pause for both sides together. Blocked force counts. Set to zero for a fixed pause."]
	},
	"Attachment compression":{
		"compression_on":["Compression"],
		"compress_x":["Horizontal",0,100,1,"%","How much of the horizontal offset to remove. At 100% the attachment edges line up. Card width stays fixed."],
		"compress_y":["Vertical",0,100,1,"%","How much of the vertical offset to remove. At 100% the attachment tops line up. Card height stays fixed."],
		"compress_start_ms":["Start offset",0,300,5," ms","Delay from the start of windup. Compression starts by contact."],
		"compress_ms":["Compress",0,500,5," ms","How long attachments take to tuck in. The tuck finishes by contact."],
		"restore_ms":["Restore",0,600,5," ms","How long attachments take to spread back out after hit-stop."]
	},
	"Recoil and return":{
		"recoil_on":["Recoil"],
		"recoil_ms":["Recoil time",0,500,5," ms","Time spent bouncing away from contact. Shorter gives a sharper kick."],
		"recoil_distance":["Recoil distance",0,100,1,"%","Fraction of the return covered by the recoil."],
		"recoil_pitch":["Recoil pitch",0,30,1," deg","Raise the rear edge as the card recoils. Requires Pitch and Recoil."],
		"twist":["Twist",0,30,1," deg","Turn the card in the plane of the table after a hit. It straightens on the way back."],
		"damage_scale":["Damage influence",0,3,0.05,"x","Bigger hits push farther. Losing more of the remaining Might adds more tilt and twist."],
		"return_ms":["Return time",0,750,5," ms","Time to glide back to the charge slot after the initial kick."],
		"overshoot":["Overshoot",0,30,1,"%","How far a hit card slides past its slot, as a percentage of card length. Requires Settle time."],
		"settle_ms":["Settle time",0,600,5," ms","Time to ease back into the slot after overshooting it. Zero disables overshoot."]
	},
	"Landing":{
		"slam_on":["Slam"],
		"slam_ms":["Slam duration",0,600,5," ms","Time for a defeated card to lift and hit the table during Casualties."],
		"slam_lift":["Slam lift",0,50,1,"%","How high the defeated card rises before the drop, as a percentage of its length."],
		"slam_force":["Slam force",0,3,0.05,"x","Strength of the landing puff and camera bump when the defeated card hits the table."],
		"attack_skid":["Skid opacity",0,2,0.05,"x","Visibility of the sand kicked up where each stack lands."]
	},
	"Skid trails":{
		"attack_skid_start":["Start on return",0,100,1,"%","Percentage of the return journey before the skid begins."],
		"attack_skid_lifetime":["Lifetime",0.05,1.5,0.01," s","Time from the first skid puff until the last trace fades."],
		"attack_skid_width":["Width",0.1,3,0.05,"x","How wide the dust spreads beside each trailing corner."],
		"attack_skid_length":["Length",0.1,3,0.05,"x","How far each trail extends back toward the collision."],
		"attack_skid_density":["Density",0,3,0.05,"x","Number of small dust puffs along each skid. Zero removes the trails."]
	},
	"Battle tokens":{
		"token_sand":["Sand density",0,3,0.05,"x","Scales the grain count for forming and discarded tokens. Zero hides the grains."],
		"token_flow":["Sand drift",0,3,0.05,"x","How far sand drifts as a token forms or dissolves. Raise this to carry discarded grains farther with the wind."],
		"token_form_ms":["Form from sand",40,1200,5," ms","Time for a new token to take shape beside its unit."],
		"token_slide_ms":["Slide under",40,1200,5," ms","Duration of the glide beneath the rising fighter."],
		"token_overlap":["Form and tuck overlap",0,100,1,"%","How much of forming overlaps sliding. Zero waits for the print to finish."],
		"token_lift":["Fighter lift",0,15,0.5,"%","How high the fighter lifts as a token forms, relative to card length."],
		"token_loss_ms":["Dissolve",40,1200,5," ms","How long a token takes to disappear beneath its fighter."],
		"token_cascade_ms":["Defeat cascade",0,400,5," ms","Delay between discarded tokens on one defeated fighter. Zero dissolves them together."],
		"token_close_start":["Start closing gap",0,100,1,"%","How far the last spent token has dissolved before the remaining sheets start moving."],
		"token_close_ease":["Gap easing",0,1,0.05,"fraction","Zero slides at constant speed. One gently accelerates and settles."],
		"token_close_ms":["Close gap",40,900,5," ms","How long the remaining attachments take to close the gap left by a spent token."],
		"token_vertical":["Form lower",-25,25,1,"%","Vertical offset from the owner while forming. Positive moves toward you and clears the bell plaque."],
		"token_offset":["Form beside unit",100,145,1,"%","Distance to the new token’s centre as a percentage of card width."],
		"token_stagger_ms":["Delay per copy",0,400,5," ms","Delay between consecutive tokens when several appear or disappear together."]
	},
	"Discarded token sand":{
		"token_life_scale":["Dispersal time",0.1,2,0.01,"x","Multiplier on grain lifetime for faster combat dispersal. Does not delay the next action."],
		"token_linger_ms":["Grain lifetime",300,4000,50," ms","How long each discarded token grain lasts. The Dissolve control sets how quickly the token itself disappears."],
		"token_opacity":["Grain opacity",0,1,0.01,"fraction","How solid the grains look before fading. Lower this for a lighter cloud."],
		"token_cursor":["Pointer response",0,3,0.05,"x","Scales how strongly pointer movement pushes discarded grains. Zero removes this response."],
		"token_swirl":["Swirl strength",0,3,0.05,"x","Scales turbulence for discarded grains. Higher values give them more curling paths."],
		"token_gold_ms":["Gold transition",0,1200,5," ms","Time for grains to change from the token's colors to gold. Zero turns them gold immediately."],
		"token_fade":["Fade starts",0,0.9,0.01,"fraction","Percentage of each grain's lifetime before it starts fading. Higher values keep the grain visible longer."],
		"token_spread":["Initial scatter",0,3,0.05,"x","How strongly grains scatter as they leave the token. Lower this for a tighter cloud."]
	},
	"Shape":{
		"squash_on":["Squash"],
		"squash":["Squash amount",0,35,1,"%","Percentage of card length compressed at impact. Zero keeps the card rigid."],
		"stretch_on":["Stretch"],
		"stretch":["Stretch amount",0,35,1,"%","Extra length at mid-lunge. The card returns to normal length as it reaches the other card."],
	},
	"Dust":{
		"attack_dust":["Density",0,2,0.05,"x","Number of overlapping puffs. Zero hides the cloud while keeping individual grains visible."],
		"attack_dust_expansion":["Expansion",0,3,0.05,"x","How far the puffs move away from where the cards meet."],
		"attack_dust_size":["Size",0.1,3,0.05,"x","Size of each soft puff. Larger puffs cover more of the card art."],
		"attack_dust_opacity":["Opacity",0,1,0.01,"","How opaque each puff is. Lower this if the cloud hides card names."],
		"attack_dust_lifetime":["Lifetime",0.05,1.5,0.01," s","Time from impact until the cloud disappears. Fine grains have a separate lifetime."]
	},
	"Sand grains":{
		"attack_grain_size":["Grain size",0.2,3,0.05,"x","Diameter of individual grains at impact and as tokens form or dissolve. Dust puff size is separate."],
		"attack_grain_lifetime":["Lifetime",0.1,1.5,0.01," s","Longest time grains stay visible. Some settle or fade earlier."],
		"attack_grain_wind":["Wind",-3,3,0.05,"x","Negative values reverse the drift."],
		"attack_grain_curl":["Curl",0,3,0.05,"x","How strongly the drifting grains turn together."],
		"attack_grains":["Amount",0,2,0.05,"x","Number of fine grains thrown out at impact. Zero leaves only the dust cloud."],
		"attack_grain_speed":["Speed",0,3,0.05,"x","Initial speed of the spray. Higher values send grains farther and higher."],
		"attack_grain_spread":["Spread",0,3,0.05,"x","How far the grains fan out across the table at the same launch speed."],
		"attack_grain_gravity":["Gravity",0,40,0.5,"","How strongly grains fall back toward the table. Higher values pull them down sooner."]
	},
	"Camera shake":{
		"attack_shake":["Shake distance",0,2,0.05,"x","How far the camera moves. Set this and Zoom kick to zero for a still camera."],
		"attack_shake_frequency":["Shakes per second",1,50,1," Hz","Low values feel like a shove. High values vibrate more rapidly."],
		"attack_shake_duration":["Shake duration",0.02,1,0.01," s","Time from contact to a fully still camera. Fade speed can quiet it sooner."],
		"attack_shake_decay":["Fade speed",0,10,0.1,"","Higher values concentrate motion at the start. Zero fades evenly over the full duration."],
		"attack_zoom":["Zoom kick",0,5,0.1,"%","Brief push toward the board. Zoom can still move the view when Shake distance is zero."]
	}
}

const TOGGLE_HELP := {
	"windup_on":"Both cards pull back and lift together. Turn off to launch straight from their slots.",
	"pitch_on":"Allow the edge nearest each player to rise during windup, contact and recoil.",
	"compression_on":"Tuck attachments under their unit for the clash, then spread them back out.",
	"recoil_on":"Give a damaged card a quick kick away from impact before it glides home.",
	"slam_on":"Lift and drop confirmed casualties before removing their cubes. Saved units skip the slam.",
	"squash_on":"Allow cards to shorten and widen slightly at impact. Set Squash amount above zero to see it.",
	"stretch_on":"Allow cards to lengthen as they rush forward. Set Stretch amount above zero to see it.",
}

static func build(panel, groups: VBoxContainer) -> void:
	for heading in GROUPS:
		var rows: GridContainer = panel._fold(groups,heading)
		for key in GROUPS[heading]:
			var spec: Array = GROUPS[heading][key]
			var caption: Label = panel._label(rows,spec[0])
			var control: Control
			if spec.size() == 1:
				var toggle := CheckButton.new()
				toggle.button_pressed = panel.attack[key] > 0.0
				rows.add_child(toggle)
				control = toggle
			else:
				var slider := HSlider.new()
				slider.custom_minimum_size = Vector2(150,22)
				slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				slider.min_value = spec[1]
				slider.max_value = spec[2]
				slider.step = spec[3]
				slider.scrollable = false
				slider.value = panel.attack[key]
				rows.add_child(slider)
				control = slider
			control.accessibility_name = heading + " · " + spec[0]
			panel.attack_sliders[key] = control
			var value: Label = panel._label(rows,_format(panel.attack[key],spec),panel.HUD.BRASS)
			control.set_meta("readout",value)
			value.custom_minimum_size.x = 62
			value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			for part in [caption,control,value]:
				part.mouse_filter = Control.MOUSE_FILTER_STOP
				part.tooltip_text = TOGGLE_HELP[key] if spec.size() == 1 else spec[5]
			var adjust := _adjust.bind(panel,key,spec,value)
			if control is CheckButton:
				control.toggled.connect(adjust)
			else:
				(control as HSlider).value_changed.connect(adjust)

static func _format(amount: float, spec: Array) -> String:
	if spec.size() == 1: return "On" if amount > 0.0 else "Off"
	if spec[4] == "fraction": return "%d%%" % roundi(amount*100)
	return String.num(amount,2) + spec[4]

static func _adjust(raw, panel, key: String, spec: Array, label: Label) -> void:
	var amount := float(int(raw)) if raw is bool else ("%.4f" % raw).to_float()
	panel.attack[key] = amount
	label.text = _format(amount,spec)
	panel._refresh()
	panel.attack_changed.emit()

static func reset(panel) -> void:
	# Reset refreshes every value in one pass without replaying each change.
	for heading in GROUPS:
		for key in GROUPS[heading]:
			var control: Control = panel.attack_sliders[key]
			panel.attack[key] = panel.ATTACK[key]
			if control is CheckButton:
				control.set_pressed_no_signal(panel.attack[key] > 0.0)
			else:
				(control as HSlider).set_value_no_signal(panel.attack[key])
			var value := control.get_meta("readout") as Label
			value.text = _format(panel.attack[key],GROUPS[heading][key])
	panel._refresh()
	panel.attack_changed.emit()
