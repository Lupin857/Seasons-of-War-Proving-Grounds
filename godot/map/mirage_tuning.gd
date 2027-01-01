extends Control

signal camera_changed()
signal standards_changed(replay: bool)
signal materials_changed()
signal lighting_changed()
signal hand_changed()
signal battle_changed()
signal attack_changed()

const Feel = preload("res://map/feel.gd")
const AttackTuning = preload("res://map/attack_tuning.gd")
# Caption, lower and upper limits, step and display unit.
const CONTROLS := {
	"fade_in_ms":["Glow fade in",0,1000,5," ms"],
	"fade_out_ms":["Glow fade out",0,1500,5," ms"],
	"card_sand":["Card sand",0,3,0.05,"x"],
	"field_sand":["Destination sand",0,3,0.05,"x"],
	"rim_px":["Edge width",0.3,3,0.1," px"],
	"glow":["Glow",0,3,0.05,"x"],
	"density_fx":["Sand density",0,10,0.05,"x"],
	"grain_size":["Grain size",0.2,3,0.05,"x"],
	"grain_speed":["Sand speed",0,3,0.05,"x"],
	"grain_life":["Grain lifetime",0.15,6,0.05," s"],
	"grain_randomness":["Lifetime variation",0,100,1,"%"],
	"grain_wind":["Wind influence",0,5,0.05,"x"],
	"grain_turbulence":["Turbulence",0,5,0.05,"x"],
	"swirl_pulse":["Swirl pulsing",0,2,0.05,"x"],
	"swirl_drift":["Swirl drift",0,3,0.05,"x"],
	"wake_force":["Card airflow",0,4,0.05,"x"],
	"wake_curl":["Sand at corners",0,4,0.05,"x"],
	"wake_scale":["Swirl scale",0.25,4,0.05,"x"],
	"wake_ms":["Wake duration",0,1800,5," ms"],
	"glint_speed":["Traveling light",0,3,0.05,"x"],
	"hover_gain":["Hover brightness",1,3,0.05,"x"],
	"burst":["Order burst",0,3,0.05,"x"],
	"spring":["Hand speed",20,48,1," rad/s"],
	"damping":["Damping",0.65,1.15,0.01,""],
	"lift":["Hover lift",0,0.2,0.005,"%"],
	"spread":["Fan spread",0,0.65,0.01,"%"],
	"cascade":["Neighbor delay",0,25,1," ms"],
	"inertia":["Drag inertia",0,2,0.05,"x"],
	"grip_trail":["Grip trail",0,30,1," px"],
	"drag_tilt":["Drag tilt",0,24,0.1," deg"],
	"grip":["Grip influence",0,1,0.01,"%"],
	"impact":["Landing impact",0,2,0.05,"x"],
	"hand_retract_ms":["Hand Retract",100,800,5," ms"],
	"return_ms":["Other returns",100,600,5," ms"],
	"order_cancel_ms":["Cancel drag",60,1500,5," ms"],
	"order_reflow_ms":["Close gap",60,1500,5," ms"],
	"order_flight_ms":["Play flight",80,1500,5," ms"],
	"order_distance_ms":["Extra travel",0,700,5," ms"],
	"order_flip_delay_ms":["Flip start",0,900,5," ms"],
	"order_flip_ms":["Flip duration",40,1200,5," ms"],
	"order_reveal_ms":["Reveal order",60,1500,5," ms"],
	"order_withdraw_ms":["Hand exit",60,1500,5," ms"],
	"magnet":["Target pull",0,0.35,0.01,"%"],
	"finish":["Satin reflection",0,3,0.05,"x"],
}
const HUD = preload("res://game_hud_style.gd")
const Presets = preload("res://map/tabletop_defaults.gd")
static var DEFAULTS: Dictionary:
	get: return Presets.tabs.Hover.merged(Presets.tabs.Sand)
static var SHOP: Dictionary = Presets.tabs.Shop
var shop_rows: GridContainer
var battle_rows: GridContainer
var shop := SHOP.duplicate()
static var CAMERA: Dictionary = Presets.tabs.Camera
const CAMERA_RANGES := {
	"board_scale":[85,100,.25], "side_inset":[0,2.5,.05],
	"angle":[0,35,.05], "height":[.7,1.6,.01], "hand_face":[0,100,1],
	"hand_plan_self":[-65,30,1], "hand_plan_rival":[-15,85,1],
	"hand_shop_self":[-60,30,1], "hand_shop_rival":[-30,30,1],
	"hand_draft":[-60,30,1], "hand_formation":[-20,20,1],
	"hand_bench":[-20,20,1], "hand_lineup_rival":[-30,30,1],
}
var camera := CAMERA.duplicate()
var standards: Dictionary = Presets.tabs.Standards.duplicate()
var finishes: Dictionary = Presets.tabs.Materials.duplicate()
var lighting: Dictionary = Presets.tabs.Lighting.duplicate()
var _lighting_batch := false
static var BATTLE: Dictionary = Presets.tabs.Battle
var battle := BATTLE.duplicate()
static var ATTACK: Dictionary = Presets.tabs.Attack
var opening: Dictionary = Presets.tabs.Opening.duplicate()
var attack := ATTACK.duplicate()
var attack_rows: GridContainer
var duel_rows: GridContainer
var attack_sliders := {}
var _camera_dragging := false
var pages: TabContainer
var navigation: Control
const VisualHelp = preload("res://map/visual_help.gd")
const MULTIPLIERS := ["parallax", "wind", "cursor_force", "turbulence", "density"]
const SAND_LIMITS := {
	"dismiss":1500, "linger":6000, "gold_time":2000, "wind":5,
	"cursor_force":5, "cursor_radius":500, "turbulence":5, "density":5,
}
const BATTLE_GROUPS := {
	"Formation and hand":["formation_ms","slide_ms","formation_spacing","formation_fan","formation_curve"],
	"Attachments":["attachment_left","attachment_up","attachment_tilt","attachment_slide","attachment_overlap","attachment_pull_ms","attachment_insert_ms","attachment_bench_ms","attachment_cancel_ms"],
	"Camera and lighting":["battle_angle","zoom_percent","vignette","vignette_in_ms","vignette_out_ms"],
	"Wooden damage cubes":["cube_roughness","cube_grain","cube_wear","cube_shadow","cube_softness"],
	"Deck gathering":["deck_compress_ms","gather_ms","gather_stagger","deck_drop_ms","deck_puff","deck_puff_ms","extend_ms","pre_charge_ms"],
	"Combat timing":["charge_ms","defeat_ms","home_ms","step_pause_ms"],
	"Damage physics":["cube_scale","cube_gravity","cube_height","cube_bounce","cube_tumble",
		"cube_drift","cube_friction","cube_linear_damp","cube_angular_damp","cube_edge_drag"],
	"Wound sand":["cube_sand_ms","cube_linger_ms","cube_density","cube_grain_size","cube_opacity",
		"cube_wind","cube_swirl","cube_cursor","cube_red","cube_gold_ms","cube_fade","cube_spread"]
}
# Minimum, maximum and increment. Unlisted durations use milliseconds.
const BATTLE_RANGES := {
	"attachment_overlap":[0,100,1],"cube_red":[0,1,0.05],
	"cube_grain":[0,2,0.05],"cube_wear":[0,2,0.05],"cube_shadow":[0,2,0.05],"cube_softness":[0.2,2,0.05],
	"vignette_in_ms":[0,1200,5],"vignette_out_ms":[0,380,5],
	"attachment_tilt":[0,25,1],"attachment_slide":[0,80,1],
	"attachment_pull_ms":[80,900,5],"attachment_insert_ms":[80,1200,5],
	"attachment_bench_ms":[80,1200,5],"attachment_cancel_ms":[80,1200,5],
	"deck_compress_ms":[0,1500,10],"gather_stagger":[0,75,1],"deck_drop_ms":[0,1500,10],
	"deck_puff":[0,200,5],"deck_puff_ms":[0,1500,10],"extend_ms":[0,1500,10],"pre_charge_ms":[0,3000,10],
	"formation_spacing":[70,115,1], "formation_fan":[0,6,0.25], "formation_curve":[0,1.5,0.1],
	"attachment_left":[0,15,1], "attachment_up":[8,22,1], "battle_angle":[0,35,1],
	"zoom_percent":[75,105,1], "vignette":[0,0.9,0.01], "step_pause_ms":[0,3000,5],
	"cube_scale":[0.5,1.8,0.05], "cube_gravity":[0.4,2,0.05],
	"cube_bounce":[0,0.8,0.01], "cube_tumble":[0,3,0.05], "cube_height":[2,14,0.5],
	"cube_drift":[0,6,0.1], "cube_friction":[0.1,1,0.01], "cube_linear_damp":[0.1,12,0.1],
	"cube_angular_damp":[0.1,15,0.1], "cube_edge_drag":[0,60,1],
	"cube_roughness":[0.2,1,0.05], "cube_linger_ms":[300,4000,50],
	"cube_density":[0,5,0.05],"cube_grain_size":[0.3,3,0.05],"cube_opacity":[0,1,0.01],
	"cube_wind":[0,3,0.05],"cube_swirl":[0,3,0.05],"cube_cursor":[0,3,0.05],
	"cube_gold_ms":[0,1200,5],"cube_fade":[0,0.9,0.01],"cube_spread":[0,3,0.05]
}
const CAPTIONS := {
	"cube_grain":"Wood grain","cube_wear":"Edge wear","cube_shadow":"Contact strength","cube_softness":"Contact softness",
	"vignette":"Surroundings dimming","vignette_in_ms":"Fade in","vignette_out_ms":"Fade out",
	"attachment_overlap":"Lift and tuck overlap","cube_red":"Red grain tint",
	"attachment_tilt":"Edge tilt","attachment_slide":"Unit slide",
	"attachment_pull_ms":"Lift from unit","attachment_insert_ms":"Tuck under unit",
	"attachment_bench_ms":"Return to bench","attachment_cancel_ms":"Tuck back on cancel",
	"hand_face":"Hand facing", "formation_spacing":"Card spacing", "formation_fan":"Fan angle", "formation_curve":"Fan curve",
	"hand_plan_self":"Your planning hand", "hand_plan_rival":"Rival planning hand",
	"hand_shop_self":"Your shop hand", "hand_shop_rival":"Rival shop hand",
	"hand_draft":"Shared draft", "hand_formation":"Your formation",
	"hand_bench":"Your bench", "hand_lineup_rival":"Rival lineup",
	"board_scale":"Board size", "side_inset":"Side inset",
	"cube_gravity":"Gravity", "cube_height":"Drop height", "cube_bounce":"Bounce", "cube_tumble":"Tumble",
	"cube_drift":"Sideways drift", "cube_friction":"Friction", "cube_linear_damp":"Linear damping",
	"cube_angular_damp":"Spin damping", "cube_edge_drag":"Edge drag",
	"cube_roughness":"Wood roughness", "cube_linger_ms":"Particle lifetime",
	"cube_density":"Wound grain count","cube_grain_size":"Wound grain size","cube_opacity":"Grain opacity",
	"cube_wind":"Wind response","cube_swirl":"Swirl strength","cube_cursor":"Pointer response",
	"cube_gold_ms":"Gold transition","cube_fade":"Fade starts","cube_spread":"Initial scatter",
	"cube_scale":"Cube size", "cube_sand_ms":"Cube dissolve",
	"attachment_left":"Step left", "attachment_up":"Step up", "battle_angle":"Battle angle",
	"formation_ms":"Lift into formation", "slide_ms":"Reorder slide",
	"deck_compress_ms":"Tuck attachments","gather_ms":"Gather decks","gather_stagger":"Stagger units",
	"deck_drop_ms":"Land both decks","deck_puff":"Impact puff strength","deck_puff_ms":"Impact puff lifetime",
	"extend_ms":"Reveal attachments","pre_charge_ms":"Pause before charge",
	"charge_ms":"Charge", "defeat_ms":"Defeat", "home_ms":"Return to mat",
	"step_pause_ms":"Between steps", "zoom_percent":"Battle zoom", "dismiss":"Erosion", "linger":"Sand lifetime", "gold_time":"Turn to gold", "wind":"Wind strength",
	"retract":"After draw retract", "tray_drag_ms":"Tray card retract", "drag_clear":"Hand drag clear",
	"tray_pickup_ms":"Card lift", "tray_return_ms":"Tray return",
	"cursor_force":"Cursor influence", "cursor_radius":"Cursor radius", "turbulence":"Turbulence", "density":"Grain density",
	"hover": "Hover delay", "sand": "Sand trail", "angle":"Angle from vertical", "height":"Camera height",
	"parallax": "Preview & hand tilt", "inspector_tilt": "Inspector tilt", "gap": "Preview gap", "table_tilt": "Tabletop tilt"}

# Keyed by the first slider in each section. Copy and Reset still operate
# on the existing tab dictionaries, independent of visual grouping.
const SECTIONS := {
	"board_scale":"Framing", "angle":"Perspective", "hand_face":"Hands",
	"hover":"Preview timing", "parallax":"Tilt & placement",
	"dismiss":"Dissolve", "wind":"Wind & cursor",
	"tray_enter":"Draw & purchase", "deck_return":"Sales & closing",
	"fade_in_ms":"Selection glow", "card_sand":"Sand grains",
	"grain_wind":"Wind & swirls", "wake_force":"Drag trail",
	"spring":"Hand movement", "inertia":"Dragging", "hand_retract_ms":"Hand timing", "order_cancel_ms":"Planning orders", "magnet":"Placement & finish",
}
const HAND_OFFSET_HELP := " Offsets use a percentage of card height. Zero restores the original position."
const HELP := {
	"cube_grain":"Contrast of the wood fibres and cut ends.",
	"cube_wear":"How much of the lighter wood shows at worn edges.",
	"cube_shadow":"Darkness of the shadow directly below each damage cube.",
	"cube_softness":"Blur along the edge of a cube’s shadow.",
	"vignette_in_ms":"Time for table surfaces to darken during formation.",
	"vignette_out_ms":"Time for table surfaces to brighten on return to the map.",
	"board_scale":"100% fills the normal frame. Reduce to pull back and show more wood around the whole board. Battle zoom is on the Battle tab.",
	"side_inset":"Bring each parchment edge inward by this percentage of the map width. Fields and bell follow the paper. Card sizes stay fixed.",
	"hand_face":"0% lays your planning, shop and formation hands flat. 100% faces them toward the camera. Adjust preview tilt on Hover.",
	"hand_plan_self":"Move your planning hand. Positive moves up toward the board." + HAND_OFFSET_HELP,
	"hand_plan_rival":"Move the rival's planning hand. Positive moves down from the top edge." + HAND_OFFSET_HELP,
	"hand_shop_self":"Move your shop hand. Positive moves up." + HAND_OFFSET_HELP,
	"hand_shop_rival":"Move the rival's shop hand beside the tray. Positive moves up." + HAND_OFFSET_HELP,
	"hand_draft":"Move the shared draft cards. Positive moves up." + HAND_OFFSET_HELP,
	"hand_formation":"Positive moves your formation up. Lowering it can push the bench down until it reaches the screen margin." + HAND_OFFSET_HELP,
	"hand_bench":"Positive moves bench cards up. Travel stops near the formation or the bottom of the screen. Raise the formation for more room." + HAND_OFFSET_HELP,
	"hand_lineup_rival":"Move the rival's lineup. Positive moves down." + HAND_OFFSET_HELP,
	"formation_spacing":"Spacing between neighboring centers as a percentage of card width.",
	"formation_fan":"Rotation between consecutive cards in both formation rows.",
	"formation_curve":"How much the outer cards bend down in the formation fan.",
	"cube_height":"How many cube widths above the illustration the drop starts.",
	"cube_gravity":"Strength of gravity during the drop.",
	"cube_bounce":"How strongly cubes rebound after impact.",
	"cube_tumble":"Amount of spin as the cubes fall.",
	"cube_drift":"Initial sideways speed in cube widths per second. Set to zero for a vertical drop.",
	"cube_friction":"How strongly the wood grips the card and other cubes on contact.",
	"cube_linear_damp":"How quickly a cube loses speed, even in the air. Higher values shorten its travel.",
	"cube_angular_damp":"How quickly a cube stops spinning. Lower values let it tumble longer.",
	"cube_edge_drag":"Slows outward motion near the edge of the illustration. Set to zero to disable.",
	"cube_roughness":"Higher values soften the reflection on the wood.",
	"cube_linger_ms":"How long the grains linger after the wood breaks apart.",
	"cube_density":"Scales the Mirage grain count for wound cubes. Zero hides the grains. Higher counts can cost more to draw.",
	"cube_grain_size":"Size of each wound grain. Increase this to make individual grains easier to see without adding more.",
	"cube_opacity":"How solid each wound grain looks before it fades. Lower this for a lighter dust cloud.",
	"cube_wind":"Scales the shared wind for wound grains. Higher values carry them farther across the table.",
	"cube_swirl":"Scales turbulence for wound grains. Raise this for more curling paths or lower it for steadier drift.",
	"cube_cursor":"Scales how strongly pointer movement pushes wound grains. Zero removes this response.",
	"attachment_overlap":"How much of the tuck happens while the fighter is still lifting. Zero separates the motions.",
	"cube_red":"Strength of the red tint when a wound breaks into sand.",
	"cube_gold_ms":"Time for wound grains to change from red to gold. Zero turns them gold immediately.",
	"cube_fade":"Percentage of each grain's lifetime before it starts fading. At 32%, fading begins about a third of the way through.",
	"cube_spread":"How strongly grains scatter as they leave a wound cube. Lower this to keep the cloud closer to the cube at first.",
	"cube_scale":"Size of each damage marker relative to its unit.",
	"cube_sand_ms":"How long a removed damage marker takes to turn to sand.",
	"attachment_tilt":"Raise the edge facing the attachment as it slides out or in.",
	"attachment_slide":"How far the unit moves away, as a percentage of its width.",
	"attachment_pull_ms":"Time to pull a token or gear card clear of its unit. A quick release waits for this step to finish.",
	"attachment_insert_ms":"Time to slide a loose or transferred attachment under its new unit and settle the stack.",
	"attachment_bench_ms":"Time for a detached card to return to the bench after a successful drop there. The initial lift is separate.",
	"attachment_cancel_ms":"Time to slide an attachment back under its original unit after cancellation or an invalid drop.",
	"attachment_left":"Left offset per additional attachment, as a percentage of card width.",
	"attachment_up":"Upward offset per additional attachment, as a percentage of card height.",
	"battle_angle":"Camera angle from overhead while fighting.",
	"formation_ms":"Time to lift staged units into the ordering row.",
	"slide_ms":"How quickly units make room for a dragged unit.",
	"deck_compress_ms":"Time for attachments to slide under their units when you confirm formation. Zero tucks them instantly.",
	"gather_ms":"Time for both rows to stack in fighting order, including the stagger between units. The landing comes next.",
	"gather_stagger":"Share of gather time between the first and last unit starting to move. Zero moves everyone together. Higher values build each pile from the bottom up in quicker flights.",
	"deck_drop_ms":"Time for both completed decks to drop onto the table together. Zero lands them instantly.",
	"deck_puff":"Amount of dust and sand kicked up when the decks land. Zero turns off the puff on both sides.",
	"deck_puff_ms":"How long dust and sand linger after landing. The pause before charge starts once both the puff and attachment reveal finish. Zero disables the puff.",
	"extend_ms":"Time for the top unit's attachments to slide into view after landing and whenever a new unit reaches the top.",
	"pre_charge_ms":"Reading pause after the decks open at normal speed. Ability notes can hold the first charge longer. Between steps controls later pauses.",
	"charge_ms":"Time to move the next fighter from deck to charge.",
	"defeat_ms":"Time to turn a defeated fighter face down and land on its pile.",
	"home_ms":"Time to return units to their final positions after combat.",
	"step_pause_ms":"Minimum reading pause after movement at normal speed. Ability notes may take longer.",
	"vignette":"Darken parchment, rugs and wood during formation and battle. Card ink, satin and tabletop lights stay unchanged. Zero restores normal surfaces.",
	"zoom_percent":"Percentage of the centered battle framing. Updates between movements.",
	"hover":"How long the pointer rests on a card before its preview starts.",
	"shimmer":"How long the faint image shimmers before the print appears.",
	"reveal":"How long the print takes to become fully readable.",
	"sand":"How long the flecks around a newly revealed preview last.",
	"switch":"How long the new print brightens when moving between previews.",
	"parallax":"How far a preview or hand card turns as the pointer moves across it.",
	"inspector_tilt":"Maximum tilt of a card in an open pile.",
	"gap":"Space between a tabletop card and its preview.",
	"table_tilt":"Maximum tilt of an exposed card on the table.",
	"dismiss":"Time for the preview to break into sand.",
	"linger":"How long released sand can stay in the air.",
	"gold_time":"How long grains keep the print colors before turning gold.",
	"wind":"Strength of the background current carrying sand.",
	"cursor_force":"How strongly pointer movement pushes nearby grains.",
	"cursor_radius":"Distance around the pointer where grains feel its movement.",
	"turbulence":"Strength of the swirls in the sand.",
	"density":"Number of grains released by a dissolving preview.",
	"tray_enter":"Time for the tray to slide down into view.",
	"deal":"Time for each drawn card to reach the shop hand.",
	"deal_stagger":"Delay between the two cards drawn together.",
	"retract":"Time to tuck the unit decks above the screen after drawing.",
	"tray_pickup_ms":"Time for a card picked up from the tray to reach its full size.",
	"tray_return_ms":"Time for the tray to slide back after a purchase, sale or cancelled drag.",
	"tray_drag_ms":"Time for the tray to move on pickup of a tray card or unfold for a sale.",
	"drag_clear":"Time for the tray to move away during a shop hand drag or reopen for deck returns.",
	"purchase_flip":"Time for a purchase to fly to its destination.",
	"deck_return":"Time to tuck a sold unit or unused shop card beneath its deck.",
	"return_stagger":"Delay between unused cards returning to the decks.",
	"tray_exit":"Time for the tray to leave after every card has returned.",
	"angle":"0 degrees looks straight down. Increase to see the sides of cards, bowls and standards.",
	"height":"Raise the camera to make both seats look more equal in size. Lower it to emphasize the near seat. The lens compensates to keep the board framed.",
	"fade_in_ms":"Time for legal cards, battlefields and bases to light up. Zero shows the glow immediately.",
	"fade_out_ms":"Time for a full glow to disappear. Input and new grains stop immediately. Airborne sand lives on.",
	"rim_px":"Width of the bright line along the card or destination edge.",
	"glow":"Brightness of the soft halo outside the line.",
	"glint_speed":"Speed of the highlight traveling around the edge.",
	"hover_gain":"Extra brightness when the pointer rests on a card or target.",
	"burst":"Flash of light and sand as an order resolves.",
	"card_sand":"Sand emitted by selectable cards. Zero leaves only the glow.",
	"field_sand":"Sand emitted by legal drop targets, including bases. Zero leaves only the glow.",
	"density_fx":"Overall grain count for both cards and destinations.",
	"grain_size":"Size of each grain. Increase density for more grains.",
	"grain_speed":"How fast airborne grains move.",
	"grain_life":"How long selection sand can linger after release.",
	"grain_randomness":"Variation in grain lifetime. Higher values spread out the fade.",
	"grain_wind":"How strongly the wind carries selection sand.",
	"grain_turbulence":"Strength of irregular movement within the airflow.",
	"swirl_pulse":"How much the swirl changes strength over time. Zero removes pulsing.",
	"swirl_drift":"How fast the swirl pattern shifts. Lower values look steadier.",
	"wake_force":"How strongly a dragged card pushes nearby sand.",
	"wake_curl":"How much sand curls around the corners of a dragged card.",
	"wake_scale":"Size of the swirls behind the dragged card.",
	"wake_ms":"How slowly the air settles after the card stops moving.",
	"spring":"Speed at which the hand responds to hovering.",
	"damping":"How quickly the fan settles. Lower values let the cards bounce.",
	"lift":"How far the hovered card rises, as a fraction of its height.",
	"spread":"How far neighboring cards move aside to show the hovered card.",
	"cascade":"Delay between neighboring cards moving in sequence.",
	"inertia":"How slowly the tilt responds to changes in direction.",
	"grip_trail":"Maximum distance the grip trails behind a moving pointer. Zero keeps the grip under the pointer.",
	"drag_tilt":"Maximum tilt while dragging.",
	"grip":"How much the original pickup point influences the card's pose.",
	"impact":"Strength of the landing motion.",
	"hand_retract_ms":"Time for the other cards to move down when a drag starts.",
	"return_ms":"Return timing for shop cards, formation and other non-order drags.",
	"order_cancel_ms":"Time for a canceled order and its neighbors to settle back into the hand.",
	"order_reflow_ms":"Time for the remaining orders to regroup after a successful play.",
	"order_flight_ms":"Base travel time. Landing waits for the flip to finish.",
	"order_distance_ms":"Extra travel time for a distant target. Set to zero for a fixed flight time.",
	"order_flip_delay_ms":"Delay from playing an order to starting its face-down turn.",
	"order_flip_ms":"Time to turn the played order face down. A long flip extends the flight.",
	"order_reveal_ms":"Time to turn an order face up during resolution.",
	"order_withdraw_ms":"Time for the hands to leave when planning ends.",
	"magnet":"How far a held card shifts toward a legal target.",
	"finish":"Multiplies the card reflection strength set in Lighting.",
}

# The preview and hover timer share this dictionary, including after Reset.
var timings: Dictionary = DEFAULTS.duplicate()
var _sliders := {}
var _panel: PanelContainer
var _summary: Label
var _copy: Button
var diagnostics: VBoxContainer

func _enter_tree() -> void:
	RenderingServer.global_shader_parameter_set("oasis_satin", Feel.values.finish)

func _exit_tree() -> void:
	RenderingServer.global_shader_parameter_set("oasis_satin", 1.0)

func setup() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	if not (OS.has_feature("oasis_playtest") or OS.is_debug_build()):
		set_process_input(false)
		return
	_panel = PanelContainer.new()
	_panel.hide()
	_panel.position = Vector2(14, 94)
	_panel.mouse_filter = MOUSE_FILTER_STOP
	_panel.mouse_force_pass_scroll_events = false
	var plate := HUD.band(14, 12)
	plate.set_border_width_all(1)
	plate.set_corner_radius_all(8)
	_panel.add_theme_stylebox_override("panel", plate)
	add_child(_panel)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 8)
	_panel.add_child(body)
	var header := HBoxContainer.new()
	body.add_child(header)
	var title := _label(header, "Tabletop tuning", HUD.BRASS)
	title.add_theme_font_size_override("font_size", 19)
	title.size_flags_horizontal = SIZE_EXPAND_FILL
	title.mouse_filter = MOUSE_FILTER_STOP
	title.mouse_default_cursor_shape = CURSOR_MOVE
	title.gui_input.connect(_drag_header)
	_button(header, "Hide   F6", _panel.hide)
	pages = TabContainer.new()
	body.add_child(pages)
	pages.get_tab_bar().add_theme_font_size_override("font_size",15)
	var hover_rows := _page(pages, "Hover")
	var wind_rows := _page(pages, "Sand")
	shop_rows = _page(pages, "Shop")
	var selection := _page(pages, "Selection FX")
	var motion := _page(pages, "Card Motion")
	var camera_rows := _page(pages, "Camera")
	var battle_scroll := _scroll(pages,"Battle")
	var groups := VBoxContainer.new()
	groups.size_flags_horizontal = SIZE_EXPAND_FILL
	battle_scroll.add_child(groups)
	battle_rows = _fold(groups,"Test scenarios")
	var sections := {}
	for heading in BATTLE_GROUPS:
		var group := _fold(groups,heading)
		for key in BATTLE_GROUPS[heading]: sections[key] = group
	var attack_page := VBoxContainer.new()
	attack_page.name = "Attack"
	pages.add_child(attack_page)
	attack_rows = _grid(attack_page)
	attack_page.add_child(HSeparator.new())
	var attack_scroll := _scroll(attack_page,"Settings")
	attack_scroll.size_flags_vertical = SIZE_EXPAND_FILL
	var attack_groups := VBoxContainer.new()
	attack_groups.size_flags_horizontal = SIZE_EXPAND_FILL
	attack_scroll.add_child(attack_groups)
	duel_rows = _fold(attack_groups,"Test duel setup")
	AttackTuning.build(self,attack_groups)
	var headings := {}
	for key in DEFAULTS.merged(SHOP).merged(Feel.values).merged(CAMERA).merged(BATTLE):
		var rows := wind_rows if key in SAND_LIMITS else hover_rows
		if key in SHOP: rows = shop_rows
		if key in CAMERA: rows = camera_rows
		if key in BATTLE: rows = sections[key]
		if key in CONTROLS: rows = selection if key in Feel.SELECTION else motion
		if key in SECTIONS:
			headings[rows] = SECTIONS[key]
			_label(rows, SECTIONS[key], HUD.BRASS)
			for column in 2: rows.add_child(HSeparator.new())
		var caption := _label(rows, CONTROLS[key][0] if key in CONTROLS else CAPTIONS.get(key, key.capitalize()))
		var slider := HSlider.new()
		slider.custom_minimum_size = Vector2(150, 22)
		slider.size_flags_horizontal = SIZE_EXPAND_FILL
		slider.max_value = SAND_LIMITS.get(key, {"parallax":2.0, "gap":160, "inspector_tilt":12.0, "table_tilt":5.0}.get(key, 500.0))
		slider.step = 0.05 if key in MULTIPLIERS else {"cursor_radius":1, "gap":1, "inspector_tilt":0.1, "table_tilt":0.1}.get(key, 5.0)
		slider.scrollable = false
		if key in SHOP: slider.max_value = {"tray_enter":2500,"tray_exit":2500,"retract":2500,"drag_clear":2500,"tray_pickup_ms":1000,"tray_drag_ms":1500,"tray_return_ms":1500}.get(key,950)
		if key in CAMERA:
			var camera_range: Array = CAMERA_RANGES[key]
			slider.max_value = camera_range[1]
			slider.min_value = camera_range[0]
			slider.step = camera_range[2]
			slider.value = camera[key]
			slider.drag_started.connect(func(): _camera_dragging = true)
			slider.drag_ended.connect(func(_changed):
				_camera_dragging = false
				_apply_camera())
		elif key in BATTLE:
			var limits: Array = BATTLE_RANGES.get(key,[80,1500,5])
			slider.max_value = limits[1]
			slider.min_value = limits[0]
			slider.step = limits[2]
			slider.value = battle[key]
		elif key in CONTROLS:
			var config: Array = CONTROLS[key]
			slider.min_value = config[1]
			slider.max_value = config[2]
			slider.step = config[3]
			slider.value = Feel.values[key]
		else:
			slider.value = shop[key] if key in SHOP else timings[key]
		rows.add_child(slider)
		if rows in headings: slider.set_meta("section",headings[rows])
		_sliders[key] = slider
		var value := _label(rows, _format(key), HUD.BRASS)
		_row_help(rows,key)
		value.custom_minimum_size.x = 56
		value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		slider.value_changed.connect(_adjust.bind(key, value))
	_summary = _label(body, "")
	var actions := HBoxContainer.new()
	body.add_child(actions)
	_button(actions, "Reset tab", _reset)
	_copy = _button(actions, "Copy settings", _copy_settings, "primary")
	_copy.size_flags_horizontal = SIZE_EXPAND_FILL
	get_tree().call_group("oasis_playtest", "attach_tuning", self, actions)
	_refresh()
	pages.tab_changed.connect(func(_index): _refresh())
	resized.connect(_resize_panel)
	_resize_panel()

func material_controls() -> void:
	_standard_controls()
	var column := VBoxContainer.new()
	column.size_flags_horizontal = SIZE_EXPAND_FILL
	_scroll(pages,"Materials").add_child(column)
	var wood := _fold(column,"Wooden tabletop")
	var ink := _fold(column,"Map ink and roads")
	var bowls := _fold(column,"Water bowls")
	var groups := {"terrain":ink,"route":ink,"wood":wood,
		"coin":bowls,"bowl":bowls,"paper":_fold(column,"Parchment"),"rug":_fold(column,"Both rugs"),
		"indigo":_fold(column,"Indigo fabric and embroidery"),
		"crimson":_fold(column,"Crimson fabric and embroidery")}
	var detail := {"lift":"Corner lift","pigment":"Thread brightness","emboss":"Stitch relief",
		"thread":"Thread weight","corners":"Corner stitch length","scale":"Grain scale",
		"hammering":"Hammer marks","warmth":"Color warmth","saturation":"Color saturation",
		"reflections":"Reflection strength","roughness":"Surface roughness"}
	for key in finishes:
		var group: String = key.get_slice("_",0)
		var field: String = key.get_slice("_",1)
		var rows: GridContainer = groups[group]
		if key == "wood_planks":
			_label(rows,"Oiled walnut planks")
			var toggle := CheckButton.new()
			toggle.button_pressed = finishes[key] >= .5
			rows.add_child(toggle)
			_sliders[key] = toggle
			var state := _label(rows,_format(key),HUD.BRASS)
			toggle.toggled.connect(func(on: bool): _adjust(float(int(on)),key,state))
			_row_help(rows,key)
			continue
		_label(rows,key.capitalize() if rows == ink or group == "coin" else detail.get(field,field.capitalize()))
		var slider := HSlider.new()
		if key.ends_with("_thickness") or key.ends_with("_thread") or key.ends_with("_corners") or key in ["route_width","route_spacing","wood_scale"]:
			slider.min_value = .25
		slider.max_value = 1.0 if key.ends_with("_ink") else (3.0 if key == "wood_scale" else 2.0)
		match key:
			"coin_diameter":
				slider.min_value = .70
				slider.max_value = 1.25
			"bowl_warmth":
				slider.min_value = .5
				slider.max_value = 1.5
			"bowl_brightness": slider.min_value = .25
			"bowl_roughness": slider.min_value = .5
		slider.step = .05
		slider.scrollable = false
		slider.custom_minimum_size = Vector2(150,22)
		slider.size_flags_horizontal = SIZE_EXPAND_FILL
		slider.value = finishes[key]
		rows.add_child(slider)
		_sliders[key] = slider
		var value := _label(rows,_format(key),HUD.BRASS)
		_row_help(rows,key)
		slider.value_changed.connect(_adjust.bind(key,value))

	_lighting_controls()
	diagnostics = preload("res://map/performance_panel.gd").new()
	_scroll(pages,"Performance").add_child(diagnostics)
	add_child(diagnostics.overlay)
	navigation = preload("res://map/tuning_navigation.gd").new()
	navigation.setup(self)
	_resize_panel()

func _row_help(rows: GridContainer,key: String) -> void:
	var hint: String = HELP.get(key,LIGHT_HELP.get(key,WearSettings.HELP.get(key,"")))
	if hint.is_empty(): hint = Takeover.HELP.get(key,VisualHelp.describe(key))
	for i in range(-3,0):
		var part := rows.get_child(i) as Control
		part.mouse_filter = MOUSE_FILTER_STOP
		part.tooltip_text = hint

const WearSettings = preload("res://map/wear_settings.gd")
static var LIGHT_OPTIONS: Dictionary = WearSettings.options(BASE_LIGHT_OPTIONS)
const BASE_LIGHT_OPTIONS := {
	"light_enabled":["Tent lighting",0,1,1,""],
	"light_msaa":["3D anti-aliasing",0,2,1,""],
	"light_angle":["Sun elevation",30,70,1," deg"],
	"light_direction":["Sun rotation",-180,180,1," deg"],
	"light_bounce":["Sand bounce",0,.6,.01,""],
	"light_energy":["Direct light",.4,1.4,.01,""],
	"light_fill":["Ambient fill",.2,.8,.01,""],
	"light_warmth":["Warmth",0,2,.05,"x"],
	"light_brass_mix":["Hybrid blend",0,1,0.05,""],
	"light_brass_strength":["Room brightness",0,3,0.05,""],
	"light_brass_rotation":["Room rotation",-180,180,1," deg"],
	"light_brass_blur":["Reflection softness",-3,2,0.1,""],
	"light_brass_contrast":["Room contrast",0,2,0.05,""],
	"light_brass_grain":["Brushed grain",0,2,0.05,""],
	"light_brass_polish":["Raised polish",-0.15,0.25,0.01,""],
	"light_brass_patina":["Recess roughness",0,3,0.05,""],
	"light_brass_tray":["Tray floor reflection",0,3,0.05,""],
	"light_glint":["Key strength",0,2,.01,"x"],
	"light_glint_width":["Spread",4,55,1," deg"],
	"light_glint_x":["Horizontal angle",-65,65,1," deg"],
	"light_glint_y":["Vertical angle",-65,65,1," deg"],
	"light_cursor_strength":["Cursor strength",0,3,.05,"x"],
	"light_cursor_radius":["Light reach",40,1000,5," px"],
	"light_cursor_height":["Light height",80,440,5," px"],
	"light_cursor_gloss":["Specular strength",.25,3,.05,"x"],
	"light_cursor_cards":["Card reflection",0,1,.05,"x"],
	"light_canopy":["Canopy variation",0,.35,.01,""],
	"light_motion":["Canopy movement",0,1,1,""],
	"light_speed":["Drift speed",0,3,.05,"x"],
	"light_dust_amount":["Dust amount",0,3,.05,"x"],
	"light_dust_opacity":["Dust opacity",0,1,.01,""],
	"light_dust_size":["Mote size",.25,3,.05,"x"],
	"light_dust_speed":["Dust drift speed",0,3,.05,"x"],
	"light_dust_cursor":["Cursor response",0,3,.05,"x"],
	"light_dust_cards":["Card response",0,3,.05,"x"],
	"light_contact":["Contact shadow",0,2,.05,"x"],
	"light_bias":["Normal bias",0,2,.05,""],
	"light_cast":["Sun shadow opacity",0,1,.01,""],
	"light_softness":["Contact softness",.4,2,.05,"x"],
	"light_rim":["Edge highlight",0,2,.05,"x"],
	"light_soft":["Variable softness",0,1,1,""],
	"light_source":["Sun diameter",0,5,.05," deg"],
	"light_soft_blur":["Shadow filter blur",.25,3,.05,"x"],
	"light_resolution":["Sun shadow map",0,4,1,""],
	"light_filter_quality":["Filter quality",0,5,1,""],
	"light_shadow_32":["Shadow precision",0,1,1,""],
	"light_ssao":["Ambient occlusion",0,1,1,""],
	"light_occlusion":["Darkening",0,2,.05,""],
	"light_ssao_radius":["Occlusion radius",.005,2,.005,""],
	"light_ssao_power":["Contrast",1,4,.05,""],
	"light_ssao_detail":["Fine detail",0,1,.01,""],
	"light_ssil":["Indirect lighting",0,1,1,""],
	"light_ssil_radius":["Bounce radius",.05,5,.05,""],
	"light_ssil_intensity":["Bounce strength",0,4,.05,""],
	"light_ssil_sharpness":["Sharpness",0,1,.01,""],
	"light_probe":["Reflection probe",0,1,1,""],
	"light_probe_intensity":["Reflection intensity",0,3,.05,"x"],
	"light_bow":["Resting curve",0,2,.05,"x"],
	"light_wear":["Overall wear",0,2,.05,"x"],
	"light_edges":["Edges and corners",0,2,.05,"x"],
	"light_scratch":["Scratches",0,2,.05,"x"],
	"light_scratch_visible":["Scratch visibility at rest",0,5,.05,"x"],
	"light_scratch_depth":["Scratch depth",0,4,.05,"x"],
	"light_micro":["Micro-abrasions",0,2,.05,"x"],
	"light_hairline":["Hairlines",0,2,.05,"x"],
	"light_surface":["Surface scratches",0,2,.05,"x"],
	"light_deep":["Deep scratches",0,2,.05,"x"],
	"light_smudge":["Smudge gloss",0,4,.05,"x"],
	"light_smudge_color":["Smudge discoloration",0,4,.05,"x"],
	"light_pockmarks":["Pockmark depth",0,4,.05,"x"],
	"light_specks":["Brown dirt specks",0,4,.05,"x"],
	"light_card_normal":["Linen · close",0,3,.05,"x"],
	"light_card_distance":["Linen · distance",0,3,.05,"x"],
	"light_linen_tightness":["Linen · tightness",.5,1.75,.05,"x"],
	"light_card_gloss":["Card gloss",0,2,.05,"x"],
	"light_wood_rough":["Wood roughness",.5,1.5,.01,"x"],
	"light_paper_rough":["Paper roughness",.5,1.5,.01,"x"],
	"light_rug_rough":["Rug roughness",.5,1.5,.01,"x"],
	"light_tray_depth":["Tray engraving",0,2,.05,"x"],
	"light_thread_depth":["Raised stitching",0,2,.05,"x"],
	"light_fold_depth":["Parchment folds",0,2,.05,"x"],
	"light_wood_finish":["Walnut glare control",0,2,.05,"x"],
	"light_window_mix":["Tilt reflection mix",0,1,.05,""],
	"light_window_width":["Highlight width",.4,2,.05,"x"],
	"light_window_gaps":["Soft halo",0,2,.05,"x"],
	"light_window_power":["Highlight strength",0,2,.05,"x"],
	"light_window_rest":["Resting strength",0,2,.05,"x"],
	"light_window_offset":["Highlight offset",-.25,.25,.01,""],
	"light_window_angle":["Highlight angle",-90,90,1," deg"],
	"light_preview_match":["Match source light",0,1,.05,""],
	"light_preview_brightness":["Preview brightness",.7,1.2,.01,"x"],
	"light_preview_satin":["Preview satin",0,1.5,.05,"x"],
	"light_paper_parallax":["Fold parallax",0,2,.05,"x"],
	"light_paper_steps":["Ray steps",3,10,1,""],
	"light_paper_select":["Fold selectivity",0,2,.05,"x"],
	"light_paper_creases":["Crease contrast",0,2,.05,"x"],
	"light_furl":["Edge curl",0,2,.05,"x"],
	"light_furl_width":["Curl width",.5,2,.05,"x"],
	"light_fold_smooth":["Paper smoothing",0,1,.01,""],
	"light_roll_contact":["Roll contact",0,2,.05,"x"],
	"light_walnut_mix":["New finish",0,1,.05,"x"],
	"light_sky_mix":["Sky reflection",0,1,.01,""],
	"light_walnut_polish":["Grain sheen",0,2,.05,"x"],
	"light_walnut_scuff":["Fine scuffs",0,2,.05,"x"],
	"light_walnut_parallax":["Pore parallax",0,2,.05,"x"],
	"light_fabric_mix":["New weave",0,1,.05,"x"],
	"light_fabric_weave":["Fiber relief",0,2,.05,"x"],
	"light_fabric_binding":["Raised binding",0,2,.05,"x"],
	"light_fabric_variation":["Edge variation",0,2,.05,"x"],
	"light_case_value":["Velvet brightness",.25,2,.05,"x"],
	"light_case_nap":["Velvet nap",0,2,.05,"x"],
	"light_case_brass":["Frame reflections",0,2,.05,"x"],
	"light_case_cut":["Engraving",0,2,.05,"x"],
}

const SHADOW_FILTERS := ["Hard","Very low","Low","Medium","High","Ultra"]
const SHADOW_ATLAS := "rendering/lights_and_shadows/directional_shadow/"
const LIGHT_HELP := {
	"light_enabled":"Compare with the original lighting. Your slider values are preserved.",
	"light_msaa":"Smooths geometry edges, including thin cards. Use Sun shadow map for jagged cast shadows.",
	"light_angle":"Lower sun produces longer shadows and can reveal shadow map steps.",
	"light_cursor_strength":"Move the pointer over the bell, bowl or coins to see a reflected highlight. Set to zero to turn it off on all surfaces. Only active in Full lighting.",
	"light_cursor_radius":"Maximum reach of the 3D light in equivalent pixels at 1080p. Keep reach above height to light the table.",
	"light_cursor_height":"Raise the light above the board for a broader reflection. Lower it for tighter highlights.",
	"light_cursor_gloss":"Strengthen reflections on polished surfaces while keeping the diffuse light unchanged.",
	"light_cursor_cards":"Scales the cursor highlight on cards on the table and in hand. Zero leaves it on brass only. The enlarged preview keeps its own tilt reflection.",
	"light_dust_amount":"Sets how many dust motes float above the table. Set to zero to turn off ambient dust.",
	"light_dust_opacity":"Makes each mote more visible without adding more dust. Lower it if dust distracts from card text.",
	"light_dust_size":"Changes how large each floating mote appears.",
	"light_dust_speed":"Sets how fast dust drifts when the cursor and cards are still.",
	"light_dust_cursor":"Scales the breeze from Mirage cursor influence. Set either control to zero to stop the cursor pushing dust.",
	"light_dust_cards":"Sets how strongly moving cards stir nearby dust. At 1x a card pushes harder than the cursor at 1x.",
	"light_contact":"Darkens contact where objects meet a surface. Use Sun shadow opacity for longer cast shadows.",
	"light_bias":"Raise to reduce stripes on lit faces. Too much can separate shadows from their objects.",
	"light_cast":"Strength of the shadow cast by the sun. Contact shading has its own control.",
	"light_softness":"Spreads the small shadow at the point of contact.",
	"light_soft":"When enabled, shadows soften as objects rise. Set Sun diameter above zero.",
	"light_source":"Larger angles soften distant shadows when Variable softness is on.",
	"light_soft_blur":"Smooths shadow edges. Reduce for sharper edges or raise to hide steps.",
	"light_resolution":"Doubling shadow map size uses four times the map memory.",
	"light_filter_quality":"Higher levels sample more of the map to smooth noise and cost more GPU time.",
	"light_shadow_32":"32-bit depth can reduce depth artifacts. Larger maps improve edge resolution.",
	"light_card_gloss":"Scales both surface gloss and satin highlights on cards.",
	"light_card_normal":"Sets linen grain strength on large cards and previews. As the card shrinks on screen, this fades into Distance. Set both strengths to zero for smooth stock.",
	"light_card_distance":"Sets linen grain strength on small cards across the table. As the card grows on screen, this fades into Close. Set both strengths to zero for smooth stock.",
	"light_linen_tightness":"Higher values pack finer threads into the same card. Lower values make the weave coarser. Fine threads fade as the card shrinks on screen.",
	"light_window_mix":"0% uses the original reflection. At 100%, a soft highlight follows tilt. The remaining Satin cards controls adjust this version.",
	"light_window_width":"Widens the tilt highlight across the card face.",
	"light_window_gaps":"Adds a softer glow around the central highlight.",
	"light_window_power":"Adjusts the tilt highlight on resting cards, held cards and previews. Card Motion > Satin reflection scales both versions.",
	"light_window_rest":"Sets the tilt highlight on flat cards relative to pickup. At 0x it disappears and at 1x it matches pickup strength. Held cards and previews stay unchanged.",
	"light_window_offset":"Moves the highlight across the print at a given tilt. Drag a card to judge the result.",
	"light_window_angle":"Rotates the highlight and the direction it moves as the card tilts.",
	"light_preview_match":"At 100% the preview follows the original card's angle and position under the light when opened. At 0% it uses the previous flat lighting. The satin highlight still follows your tilt.",
	"light_preview_brightness":"Adjust only the enlarged card. Start at 1x and lower it if the paper behind the rules text looks washed out.",
	"light_preview_satin":"Scale the moving highlight on enlarged cards. At 0x the sweep disappears. At 1x it uses the full satin strength. Cards in hand and on the table stay unchanged."
}

var diagnostic := 0
var _diagnostics: OptionButton

func _diagnose(index: int) -> void:
	diagnostic = index
	_diagnostics.select(index)
	lighting_changed.emit()

# Change only the light rig, preserving material, wear and quality adjustments.
const DAYLIGHT_KEYS := ["light_angle","light_direction","light_energy","light_fill",
	"light_warmth","light_bounce","light_canopy","light_source","light_cast",
	"light_softness","light_glint","light_glint_width","light_glint_x","light_glint_y"]
const DAYLIGHT := {
	"Saved lighting":[],
	"Baseline":[54,-145,.76,.44,1.,.14,0.,1.5,.85,.75,.38,18,-18,12],
	"Canvas shade":[64,-145,.51,.59,.45,.10,.04,3.5,.65,1.2,.33,24,-18,12],
	"Open tent":[48,-137,.88,.36,1.05,.16,.09,1.4,.95,.8,.57,11,-23,14],
	"Late sun":[32,-109,1.12,.33,1.85,.22,.14,.9,1.,.7,.65,9,-37,8],
	"Broken shade":[43,116,.91,.32,.85,.14,.26,1.8,.95,.9,.42,10,-26,14]
}

func daylight_settings(title: String) -> Dictionary:
	var values: Array = DAYLIGHT[title]
	var settings := {}
	for i in DAYLIGHT_KEYS.size():
		var key: String = DAYLIGHT_KEYS[i]
		settings[key] = Presets.tabs.Lighting[key] if values.is_empty() else values[i]
	settings.light_enabled = Presets.tabs.Lighting.light_enabled if values.is_empty() else 1
	settings.light_motion = Presets.tabs.Lighting.light_motion if values.is_empty() else 0
	return settings

func _daylight_selected(index: int) -> void:
	_set_lighting(daylight_settings(DAYLIGHT.keys()[index]))

const EFFECT_SWITCHES := ["light_ssao","light_ssil","light_probe","light_soft"]
const EFFECT_VIEWS := {
	"All four off": "",
	"Ambient occlusion only (SSAO)": "light_ssao",
	"Indirect lighting only (SSIL)": "light_ssil",
	"Reflection probe only": "light_probe",
	"Variable shadows only": "light_soft",
	"All four on": "all"
}

func _compare_effects(index: int) -> void:
	# Change only switches. Keep light direction, tuned strengths and map size.
	var selected: String = EFFECT_VIEWS.values()[index]
	var settings := {"light_enabled":1}
	for key in EFFECT_SWITCHES:
		settings[key] = int(selected == "all" or selected == key)
	_set_lighting(settings)

func _balanced_board() -> void:
	_set_lighting({"light_enabled":1,"light_angle":30.,"light_direction":-110.,
		"light_energy":1.38,"light_fill":.21,"light_soft":1,"light_source":1.4,
		"light_bias":1.5,"light_soft_blur":.5,"light_resolution":3,"light_shadow_32":0,
		"light_ssao":1,"light_occlusion":.55,"light_ssil":0,"light_probe":1,
		"light_probe_intensity":.6,"light_fabric_mix":1,"light_fabric_weave":.15})

func _lighting_controls() -> void:
	var column := VBoxContainer.new()
	column.size_flags_horizontal = SIZE_EXPAND_FILL
	_scroll(pages,"Lighting").add_child(column)
	var menu := MenuButton.new()
	menu.text = "Daylight presets"
	menu.tooltip_text = "Changes sun, fill, canopy, shadow softness and brass key light. Keeps surface and quality settings."
	menu.flat = false
	for title in DAYLIGHT: menu.get_popup().add_item("Saved daylight" if title == "Saved lighting" else title)
	menu.get_popup().index_pressed.connect(_daylight_selected)
	column.add_child(menu)
	var presets := HFlowContainer.new()
	column.add_child(presets)
	_button(presets,"Toggle tent",func(): _sliders.light_enabled.value = 1.0-lighting.light_enabled).tooltip_text = LIGHT_HELP.light_enabled
	_button(presets,"Low sun",_low_sun).tooltip_text = "Lowers the sun and turns off canopy variation and brass key light."
	var full := MenuButton.new()
	full.text = "Replace lighting preset"
	full.tooltip_text = "Replaces the whole Lighting tab, including card finish, wear and shadow quality."
	full.flat = false
	for title in ["Studio without brass key","Studio with brass key","Moving canopy"]: full.get_popup().add_item(title)
	full.get_popup().index_pressed.connect(func(index: int): _light_preset(index == 2,index != 0))
	presets.add_child(full)
	var surfaces := HFlowContainer.new()
	column.add_child(surfaces)
	for index in 3:
		var caption: String = ["Old surfaces","New surfaces","With parallax"][index]
		_button(surfaces,caption,_surface_preset.bind(index)).tooltip_text = "Changes cards, rugs, wood and parchment together. Use Satin cards for just the card highlight."
	_diagnostics = OptionButton.new()
	for view in ["Full lighting","Sun only","Fill and bounce only","Contact without cast","Cast without contact","No shadows or AO","Card wear mask"]:
		_diagnostics.add_item(view)
	_diagnostics.item_selected.connect(_diagnose)
	column.add_child(_diagnostics)
	var effects := MenuButton.new()
	effects.text = "Compare lighting effects"
	effects.flat = false
	effects.tooltip_text = "Isolate one effect or switch all four at once. Keeps your strengths and shadow map size."
	for title in EFFECT_VIEWS: effects.get_popup().add_item(title)
	effects.get_popup().index_pressed.connect(_compare_effects)
	column.add_child(effects)
	_button(column,"Balanced board preset",_balanced_board).tooltip_text = "Changes sun, fill, shadows, occlusion, reflections and rug weave. Reset restores the saved Lighting tab."
	var rows := _fold(column,"Daylight")
	for key in LIGHT_OPTIONS:
		if key.begins_with("wear_"):
			var section := WearSettings.section(key)
			if section != "": rows = _fold(column,section)
		if key == "light_brass_mix":
			rows = _fold(column,"Brass reflections")
			var switcher := HBoxContainer.new()
			rows.add_child(switcher)
			_button(switcher,"Original",func(): _sliders.light_brass_mix.value = 0.)
			_button(switcher,"Hybrid",func(): _sliders.light_brass_mix.value = 1.)
			_label(rows,"")
			_label(rows,"")
		if key == "light_cursor_strength": rows = _fold(column,"Cursor reflection")
		if key == "light_canopy": rows = _fold(column,"Tent canopy")
		if key == "light_dust_amount": rows = _fold(column,"Ambient dust")
		if key == "light_contact": rows = _fold(column,"Shadows and edges")
		if key == "light_soft": rows = _fold(column,"Sun shadows and resolution")
		if key == "light_ssao": rows = _fold(column,"Ambient occlusion (SSAO)")
		if key == "light_ssil": rows = _fold(column,"Indirect lighting (SSIL)")
		if key == "light_probe": rows = _fold(column,"Local reflections")
		if key == "light_bow": rows = _fold(column,"Card stock and wear")
		if key == "light_card_normal": rows = _fold(column,"Linen and gloss")
		if key == "light_wood_rough": rows = _fold(column,"Surface roughness")
		if key == "light_tray_depth":
			rows = _fold(column,"Material depth")
			var compare := HFlowContainer.new()
			rows.add_child(compare)
			_button(compare,"All off",_set_depth.bind(0.))
			_button(compare,"All on",_set_depth.bind(1.))
			_label(rows,"")
			_label(rows,"")
		if key == "light_window_mix": rows = _fold(column,"Satin cards")
		if key == "light_preview_match": rows = _fold(column,"Card previews")
		if key == "light_paper_parallax": rows = _fold(column,"Parchment relief")
		if key == "light_walnut_mix": rows = _fold(column,"Wood reflections and grain")
		if key == "light_fabric_mix": rows = _fold(column,"Woven rugs")
		if key == "light_case_value": rows = _fold(column,"Merchant case preview")
		_detail_slider(rows,key,LIGHT_OPTIONS[key],lighting[key])
		if key in LIGHT_HELP:
			var help: String = LIGHT_HELP[key]
			if key == "light_resolution":
				help += " Project uses %d px." % ProjectSettings.get_setting_with_override(SHADOW_ATLAS+"size")
			if key == "light_filter_quality":
				help += " Project uses %s." % SHADOW_FILTERS[int(ProjectSettings.get_setting_with_override(SHADOW_ATLAS+"soft_shadow_filter_quality"))]
			for i in range(-3,0):
				var part := rows.get_child(i) as Control
				part.mouse_filter = MOUSE_FILTER_STOP
				part.tooltip_text = help

func _set_depth(amount:float) -> void:
	_set_lighting({"light_tray_depth":amount,"light_thread_depth":amount,"light_fold_depth":amount,"light_wood_finish":amount,
		"light_paper_parallax":amount,"light_paper_creases":amount,"light_walnut_parallax":amount,"light_fabric_mix":amount,"light_walnut_mix":amount})

func _surface_preset(mode: int) -> void:
	var blend := 1. if mode > 0 else 0.
	var trace := 1. if mode == 2 else 0.
	_set_lighting({"light_window_mix":blend,"light_fabric_mix":blend,"light_walnut_mix":blend,
		"light_fold_depth":.75*blend,"light_thread_depth":.85*blend,"light_paper_creases":1.35*blend,
		"light_paper_parallax":trace,"light_walnut_parallax":trace})

func _low_sun() -> void:
	_set_lighting({"light_enabled":1,"light_angle":37,"light_direction":-130,"light_energy":1.02,"light_glint":0,"light_motion":0,"light_canopy":0})

func _light_preset(moving: bool, reflection := true) -> void:
	var settings: Dictionary = Presets.tabs.Lighting.duplicate()
	settings.merge({"light_angle":54,"light_direction":-145,"light_energy":.76,"light_glint":.38,"light_glint_width":18,"light_glint_x":-18,"light_glint_y":12,"light_canopy":0},true)
	settings.light_enabled = 1
	if not reflection: settings.light_glint = 0
	settings.light_motion = int(moving)
	if moving: settings.light_canopy = .16
	_set_lighting(settings)

func _set_lighting(settings: Dictionary) -> void:
	diagnostic = 0
	_diagnostics.select(0)
	_lighting_batch = true
	for key in settings:
		_sliders[key].value = settings[key]
	_lighting_batch = false
	lighting_changed.emit()
	_refresh()

func _standard_controls() -> void:
	var column := VBoxContainer.new()
	column.size_flags_horizontal = SIZE_EXPAND_FILL
	_scroll(pages,"Standards").add_child(column)
	preload("res://map/standard_preview.gd").install(self,column)
	_button(column,"Replay placement",func(): standards_changed.emit(true))
	var rows := _fold(column,"Position on battlefield")
	for key in STANDARD_OPTIONS:
		if key == "standard_drop": rows = _fold(column,"Placement")
		if key == "standard_strike_ms": rows = _fold(column,"Battlefield takeover")
		if key == "standard_slack": rows = _fold(column,"Linen and suspension")
		if key == "standard_normal": rows = _fold(column,"Surface detail")
		if key == "standard_blue_x": rows = _fold(column,"Battle positions")
		if key == "standard_charge_wind": rows = _fold(column,"Battle gusts")
		if key == "standard_windup_ms": rows = _fold(column,"Winning sweep")
		if key == "standard_bounce": rows = _fold(column,"Fall and landing")
		_detail_slider(rows,key,STANDARD_OPTIONS[key],standards[key])

func _detail_slider(rows: GridContainer,key: String,spec: Array,initial: float) -> void:
	_label(rows,spec[0])
	var slider := HSlider.new()
	slider.min_value = spec[1]
	slider.max_value = spec[2]
	slider.step = spec[3]
	slider.scrollable = false
	slider.custom_minimum_size = Vector2(150,22)
	slider.size_flags_horizontal = SIZE_EXPAND_FILL
	slider.value = initial
	rows.add_child(slider)
	_sliders[key] = slider
	var value := _label(rows,_format(key),HUD.BRASS)
	_row_help(rows,key)
	slider.value_changed.connect(_adjust.bind(key,value))

const Takeover = preload("res://map/standard_settings.gd")
static var STANDARD_OPTIONS := {
	"standard_size":["Size",0.5,1.7,0.01,"x"],
	"standard_inset_x":["Inset from left",0,0.6,0.01,""],
	"standard_inset_y":["Inset from seat edge",0,0.7,0.01,""],
	"standard_yaw":["Rotation",-60,60,1,"°"],
	"standard_drape":["Forward drape",0,0.55,0.01,""],
	"standard_drop":["Start height",0,2.0,0.01,""],
	"standard_land_ms":["Descent",100,1200,10," ms"],
	"standard_angle":["Landing angle",0,30,1,"°"],
	"standard_rock_ms":["Rock duration",50,1000,10," ms"],
	"standard_strike_ms":["Strike approach",100,1200,10," ms"],
	"standard_fall_ms":["Topple time",100,1200,10," ms"],
	"standard_sand_ms":["Standard dissolve",80,1500,10," ms"],
	"standard_linger_ms":["Grain lifetime",0,4000,50," ms"],
	"standard_grain_size":["Grain size",.3,3,.05,"x"],
	"standard_spread":["Initial scatter",0,3,.05,"x"],
	"standard_slack":["Scallop depth",0,.032,.001,""],
	"standard_wrinkle":["Gather depth",0,.024,.001,""],
	"standard_tension":["Tension",.5,2,.05,"x"],
	"standard_shear":["Shear resistance",.2,2,.05,"x"],
	"standard_gravity":["Weight",.5,2,.05,"x"],
	"standard_friction":["Loop friction",0,3,.05,"x"],
	"standard_wind":["Cursor wind",0,3,0.05,"x"],
	"standard_reach":["Cursor wind reach",0,600,5," px"],
	"standard_card_wind":["Card wind",0,4,.05,"x"],
	"standard_breeze":["Idle breeze",0,3,.05,"x"],
	"standard_breeze_rate":["Breeze speed",.2,3,.05,"x"],
	"standard_thickness":["Cloth thickness",.001,.009,.001,""],
	"standard_body":["Bend stiffness",20,200,5,""],
	"standard_sway":["Landing impulse",0,2.5,0.05,"x"],
	"standard_sway_ms":["Cloth settle time",100,2000,10," ms"],
	"standard_normal":["Weave normals",0,3,.05,"x"],
	"standard_height":["Thread height",0,3,.05,"x"],
	"standard_brass_normal":["Brass normals",0,3,.05,"x"],
	"standard_brass_height":["Brass bump",0,3,.05,"x"]
}.merged(Takeover.OPTIONS)

func _resize_panel() -> void:
	# Keep Reset and Copy reachable even on a short window.
	pages.custom_minimum_size = Vector2(clampf(size.x - 64.0,510.0,610.0), clampf(size.y - 215.0, 100.0, 510.0))
	if navigation: navigation.matches.custom_minimum_size = pages.custom_minimum_size
	_panel.reset_size()
	_clamp_panel()

func _fold(parent: VBoxContainer, title: String) -> GridContainer:
	var section := FoldableContainer.new()
	section.title = title
	section.add_theme_color_override("font_color",HUD.BRASS)
	section.add_theme_font_size_override("font_size",15)
	parent.add_child(section)
	return _grid(section)

func _page(pages: TabContainer, title: String) -> GridContainer:
	return _grid(_scroll(pages,title))

func _scroll(pages: Container, title: String) -> ScrollContainer:
	var scroll := ScrollContainer.new()
	scroll.name = title
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	pages.add_child(scroll)
	return scroll

func _grid(container: Container) -> GridContainer:
	var rows := GridContainer.new()
	rows.size_flags_horizontal = SIZE_EXPAND_FILL
	rows.columns = 3
	rows.add_theme_constant_override("h_separation", 12)
	rows.add_theme_constant_override("v_separation", 6)
	container.add_child(rows)
	return rows

func _input(event: InputEvent) -> void:
	if _panel == null: return
	if navigation and navigation.matches.is_visible_in_tree() and event.is_action_pressed("ui_cancel"):
		navigation._clear()
		navigation.query.release_focus()
		get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F6:
		_panel.visible = not _panel.visible
		_clamp_panel()
		get_viewport().set_input_as_handled()

func avoid_panel(rect: Rect2) -> Rect2:
	if _panel == null or not _panel.is_visible_in_tree(): return rect
	var panel := _panel.get_global_rect().grow(12)
	if rect.intersects(panel):
		if panel.end.y + rect.size.y <= size.y:
			rect.position.y = panel.end.y
		elif panel.position.y >= rect.size.y:
			rect.position.y = panel.position.y - rect.size.y
		elif panel.end.x + rect.size.x <= size.x:
			rect.position.x = panel.end.x
		else:
			rect.position.x = maxf(0, panel.position.x - rect.size.x)
	return rect

func is_open() -> bool:
	return _panel != null and _panel.is_visible_in_tree()

func contains_point(point: Vector2) -> bool:
	return _panel != null and _panel.is_visible_in_tree() and _panel.get_global_rect().has_point(point)

func contains_pointer() -> bool:
	return contains_point(get_global_mouse_position())

func _drag_header(event: InputEvent) -> void:
	if event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
		_panel.position += event.relative
		_clamp_panel()

func _clamp_panel() -> void:
	_panel.position = _panel.position.clamp(Vector2.ZERO, (size - _panel.size).max(Vector2.ZERO))

func _format(key: String) -> String:
	if key in lighting:
		if key == "light_msaa": return ["Off","2×","4×"][int(lighting[key])]
		if key in ["light_window_mix","light_preview_match","light_dust_opacity"]: return "%d%%" % roundi(lighting[key]*100)
		if key == "light_resolution": return ["Project","1024 px","2048 px","4096 px","8192 px"][int(lighting[key])]
		if key == "light_filter_quality": return SHADOW_FILTERS[int(lighting[key])] if lighting[key] else "Project"
		if key == "light_shadow_32": return "16-bit" if not lighting[key] and ProjectSettings.get_setting_with_override(SHADOW_ATLAS+"16_bits") else "32-bit"
		if key == "light_ssao_radius": return String.num(lighting[key],3)
		if key in ["light_enabled","light_motion"] or key in EFFECT_SWITCHES: return "On" if lighting[key] else "Off"
		return String.num(lighting[key],2) + LIGHT_OPTIONS[key][4]
	if key in standards: return String.num(standards[key],3) + STANDARD_OPTIONS[key][4]
	if key == "wood_planks": return "Planks" if finishes[key] >= .5 else "Original"
	if key in finishes: return "%.2fx" % _sliders[key].value
	if key == "angle": return "%.2f deg" % _sliders[key].value
	if key == "height": return "%.2fx" % _sliders[key].value
	if key in ["board_scale","side_inset"]: return String.num(_sliders[key].value,2) + "%"
	if key in CONTROLS:
		var unit: String = CONTROLS[key][4]
		var amount: float = Feel.values[key]
		if unit == "%" and CONTROLS[key][2] <= 1.0: amount *= 100.0
		return String.num(amount, 2) + unit
	if key == "hand_face": return "%d%%" % _sliders[key].value
	if key in CAMERA and key.begins_with("hand_"):
		return ("%+d%%" if _sliders[key].value > 0 else "%d%%") % _sliders[key].value
	if key in ["formation_spacing","gather_stagger","deck_puff"]: return "%d%%" % battle[key]
	if key == "formation_curve": return "%.1f%%" % battle[key]
	if key == "formation_fan": return "%.2f deg" % battle[key]
	if key == "cube_height": return "%.1fx" % battle[key]
	if key in ["cube_bounce","cube_roughness","cube_friction"]: return "%.2f" % battle[key]
	if key == "cube_drift": return "%.1f w/s" % battle[key]
	if key in ["cube_linear_damp","cube_angular_damp"]: return "%.1f/s" % battle[key]
	if key == "cube_edge_drag": return "%d/s" % battle[key]
	if key in ["cube_scale","cube_gravity","cube_tumble","cube_grain","cube_wear","cube_shadow","cube_softness"]: return "%.2fx" % battle[key]
	if key in ["cube_density","cube_grain_size","cube_wind","cube_swirl","cube_cursor","cube_spread"]: return "%.2fx" % battle[key]
	if key in ["cube_opacity","cube_fade","cube_red"]: return "%d%%" % roundi(battle[key]*100)
	if key == "attachment_tilt": return "%d deg" % battle[key]
	if key in ["attachment_left","attachment_up","attachment_slide","attachment_overlap"]: return "%d%%" % battle[key]
	if key == "battle_angle": return "%d deg" % battle[key]
	if key == "vignette": return "%d%%" % roundi(battle[key]*100)
	if key == "zoom_percent": return "%d%%" % battle[key]
	if key in BATTLE: return "%d ms" % battle[key]
	if key in SHOP: return "%d ms" % shop[key]
	if key in ["table_tilt", "inspector_tilt"]: return "%.1f°" % timings[key]
	if key in ["gap", "cursor_radius"]: return "%d px" % timings[key]
	return "%.2f×" % timings[key] if key in MULTIPLIERS else "%d ms" % timings[key]

func _adjust(amount: float, key: String, value: Label) -> void:
	if key in lighting:
		lighting[key] = ("%.3f" % amount).to_float() if key == "light_ssao_radius" else ("%.2f" % amount).to_float()
		value.text = _format(key)
		if not _lighting_batch:
			lighting_changed.emit()
			_refresh()
		return
	if key in standards:
		standards[key] = snappedf(amount,0.0001)
		standards_changed.emit(false)
		value.text = _format(key)
		_refresh()
		return
	if key in finishes:
		finishes[key] = amount
		materials_changed.emit()
	elif key in CAMERA:
		# A track click may change the value before drag_started. Let that
		# event finish before deciding whether this was a keyboard adjustment.
		if not _camera_dragging: _apply_camera.call_deferred()
	elif key in CONTROLS:
		Feel.values[key] = amount
		if key == "finish": RenderingServer.global_shader_parameter_set("oasis_satin", amount)
	elif key in BATTLE:
		battle[key] = amount
		battle_changed.emit()
	elif key in SHOP: shop[key] = int(amount)
	else: timings[key] = amount if key in MULTIPLIERS or key in ["table_tilt", "inspector_tilt"] else int(amount)
	value.text = _format(key)
	_refresh()

func _apply_camera() -> void:
	if _camera_dragging: return
	var changed := false
	var hand_layout_changed := false
	for key in CAMERA:
		var amount: float = _sliders[key].value
		if not camera.has(key) or not is_equal_approx(amount, camera[key]):
			camera[key] = amount
			if key in ["hand_face","hand_formation","hand_bench","hand_lineup_rival"]: hand_layout_changed = true
			changed = true
	if changed: camera_changed.emit()
	if hand_layout_changed: hand_changed.emit()

func _refresh() -> void:
	if navigation and navigation.matches.visible:
		_summary.text = "Choose a section or setting to open its tab. Esc goes back."
		_copy.get_parent().hide()
		return
	var monitoring := pages.get_current_tab_control().name == &"Performance"
	_copy.get_parent().visible = not monitoring
	if monitoring:
		_summary.text = "60 FPS gives each frame 16.67 ms. Red marks frames over budget."
		return
	if pages.get_current_tab_control().name == &"Standards":
		_summary.text = "Use Replacement preview to test a takeover without a battle."
		_copy.text = "Copy settings"
		return
	_summary.text = "Readable after %d ms" % (timings.hover + timings.shimmer + timings.reveal)
	if pages.current_tab == 1: _summary.text = "Try dismissing a preview to see the sand"
	if pages.current_tab == 2: _summary.text = "Applies to the next Shop animation"
	if pages.current_tab in [3,4]: _summary.text = "Hover a setting for help. Changes apply live."
	if pages.current_tab == 6: _summary.text = "Cube physics apply to the next drop."
	if pages.get_current_tab_control().name == &"Attack": _summary.text = "Switch effects off to compare. Reset restores saved values."
	if pages.get_current_tab_control().name == &"Camera": _summary.text = "Release to apply on the map. Arrow keys fine-tune."
	if pages.get_current_tab_control().name == &"Opening": _summary.text = "Preview from planning or draft. Click the table to exit."
	if pages.get_current_tab_control().name == &"Materials": _summary.text = "Switch tables live. Send to Codex saves this tab for future games."
	if pages.get_current_tab_control().name == &"Lighting":
		_summary.text = "Hover for help. Reset restores the saved Lighting tab." if lighting.light_enabled else "Original lighting. Toggle tent to resume live changes."
	_copy.text = "Copy settings"

func _reset() -> void:
	if pages.get_current_tab_control().name == &"Performance":
		diagnostics.clear_history()
		return
	if pages.get_current_tab_control().name == &"Attack":
		AttackTuning.reset(self)
		return
	var defaults: Dictionary = Presets.tabs[str(pages.get_current_tab_control().name)]
	if pages.get_current_tab_control().name == &"Lighting":
		_set_lighting(defaults)
		return
	for key in defaults:
		if _sliders[key] is CheckButton:
			_sliders[key].button_pressed = defaults[key] >= .5
		else:
			_sliders[key].value = defaults[key]
	if pages.get_current_tab_control().name == &"Camera": _apply_camera()

func current_settings() -> Dictionary:
	if pages.get_current_tab_control().name == &"Standards": return standards.duplicate()
	var page := pages.get_current_tab_control()
	if page.name == &"Materials": return finishes.duplicate()
	if page.name == &"Lighting": return lighting.duplicate()
	if page.name == &"Opening": return opening.duplicate()
	if page.name == &"Attack": return attack.duplicate()
	var values := timings.merged(shop).merged(Feel.values).merged(camera).merged(battle)
	var settings := {}
	for key in _sliders:
		if page.is_ancestor_of(_sliders[key]):
			# Slider steps such as 0.05 can leave sub-step rounding noise.
			# Keep the saved and transmitted snapshot identical after JSON reload.
			var value = values[key]
			settings[key] = ("%.4f" % value).to_float() if value is float else value
	return settings

func tab_note() -> String:
	return "Oasis " + str(pages.get_current_tab_control().name) + " " + JSON.stringify(current_settings())

func _copy_settings() -> void:
	DisplayServer.clipboard_set(tab_note())
	_copy.text = "Copied"

func _label(parent: Control, caption: String, color := HUD.CREAM) -> Label:
	var label := Label.new()
	label.text = caption
	label.add_theme_font_size_override("font_size", 14)
	label.add_theme_color_override("font_color", color)
	parent.add_child(label)
	return label

func _button(parent: Control, caption: String, action: Callable, role := "secondary") -> Button:
	var button := Button.new()
	button.text = caption
	HUD.apply(button, role, true)
	button.pressed.connect(action)
	parent.add_child(button)
	return button
