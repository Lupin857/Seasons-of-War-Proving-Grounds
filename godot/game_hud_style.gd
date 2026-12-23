extends RefCounted

const TYPE: = preload("res://art/type/Marcellus-Regular.ttf")
const CREAM: = Color("#f7eddb")
const DARK_INK: = Color("#27221a")
const BRASS: = Color("#e5bc77")
const OXIDE: = Color("#1d2723")
const RULE: = Color("#9e855d")
const SYMBOLS: = {
	"water": "<path d='M12 2C10 6 5 11 5 15a7 7 0 0 0 14 0c0-4-5-9-7-13Z'/><path d='M8.5 15a3.5 3.5 0 0 0 3.5 3.5'/>",
	"holdings": "<rect x='8' y='5' width='12' height='16' rx='2'/><path d='M15 2H5a2 2 0 0 0-2 2v12'/><path d='m14 10 2 3-2 3-2-3Z'/>",
	"back": "<path d='m14 5-7 7 7 7'/>",
	"zoom": "<circle cx='10' cy='10' r='5.5'/><path d='m14 14 5 5'/>",
	"next": "<path d='m9 5 7 7-7 7'/>",
	"play": "<path d='m7 4 12 8-12 8z'/>",
	"pause": "<path d='M8 5v14m8-14v14'/>",
	"end": "<path d='m5 5 10 7-10 7zM19 5v14'/>",
	"replay": "<path d='M4 10a8 8 0 1 1 1 8M4 4v6h6'/>",
	"menu": "<path d='M4 6h16M4 12h12M4 18h16'/>",
	"more": "<circle cx='5' cy='12' r='1'/><circle cx='12' cy='12' r='1'/><circle cx='19' cy='12' r='1'/>",
	"lock": "<rect x='5' y='10' width='14' height='11' rx='2'/><path d='M8 10V7a4 4 0 0 1 8 0v3m-4 5v2'/>",
}
static var _icons: = {}

static func _plate(fill: Color, rim: Color, compact: bool, primary: bool) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = rim
	style.set_corner_radius_all(7 if primary else 4)
	style.content_margin_left = (12 if compact else 17) if primary else (8 if compact else 12)
	style.content_margin_right = style.content_margin_left
	style.content_margin_top = 4 if compact else 5
	style.content_margin_bottom = style.content_margin_top
	if primary:
		style.border_width_top=1
		style.border_width_bottom=2
		style.shadow_color=Color("#18120e4f")
		style.shadow_size=2
		style.shadow_offset=Vector2(0,1)
	return style

static func apply(button: Button, role := "secondary", compact := false) -> void:
	var primary := role=="primary"
	var normal := Color("#ddb274") if primary else (Color("#1d2723d9") if role=="surface" else Color.TRANSPARENT)
	var rim := Color("#9a6d38") if primary else Color.TRANSPARENT
	var over := Color("#efca91") if primary else Color("#f8e1b91c")
	var down := Color("#c79a60") if primary else Color("#f8e1b933")
	var ink := DARK_INK if primary else CREAM
	button.add_theme_font_override("font",TYPE)
	button.add_theme_font_size_override("font_size",14 if compact else 17)
	button.add_theme_constant_override("h_separation",5 if compact else 7)
	button.custom_minimum_size.y=maxf(button.custom_minimum_size.y,34 if compact else 40)
	button.add_theme_stylebox_override("normal",_plate(normal,rim,compact,primary))
	button.add_theme_stylebox_override("hover",_plate(over,rim,compact,primary))
	button.add_theme_stylebox_override("pressed",_plate(down,rim,compact,primary))
	button.add_theme_stylebox_override("hover_pressed",_plate(down,rim,compact,primary))
	button.add_theme_stylebox_override("disabled",_plate(Color("#aa8f6633") if primary else Color.TRANSPARENT,Color.TRANSPARENT,compact,primary))
	var ring:=_plate(Color.TRANSPARENT,Color("#b0dce4"),compact,primary)
	ring.draw_center=false
	ring.set_border_width_all(2)
	ring.shadow_size=0
	button.add_theme_stylebox_override("focus",ring)
	for state in ["font_color","font_hover_color","font_pressed_color","font_hover_pressed_color","font_focus_color"]:
		button.add_theme_color_override(state,ink)
	for state in ["icon_normal_color","icon_hover_color","icon_pressed_color","icon_hover_pressed_color","icon_focus_color"]:
		button.add_theme_color_override(state,ink)
	button.add_theme_color_override("font_disabled_color",Color("#979b90"))
	button.add_theme_color_override("icon_disabled_color",Color("#838c83"))
	button.mouse_default_cursor_shape=Control.CURSOR_POINTING_HAND

static func bar(panel: PanelContainer) -> void:
	panel.add_theme_stylebox_override("panel",band(12,6))

static func band(side_padding: float, vertical_padding: float) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color=OXIDE
	style.border_color=RULE
	style.border_width_top=1
	style.border_width_bottom=1
	style.content_margin_left=side_padding
	style.content_margin_right=side_padding
	style.content_margin_top=vertical_padding
	style.content_margin_bottom=vertical_padding
	return style

static func rule(color: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color=color
	return style

static func icon(button: Button, symbol: String) -> void:
	if not SYMBOLS.has(symbol): return
	if not _icons.has(symbol):
		var svg: String="<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 24 24' width='24' height='24' fill='none' stroke='white' stroke-width='1.9' stroke-linecap='round' stroke-linejoin='round'>"+SYMBOLS[symbol]+"</svg>"
		var img:=Image.new()
		if img.load_svg_from_string(svg,2.0)!=OK: return
		_icons[symbol]=ImageTexture.create_from_image(img)
	button.icon=_icons[symbol]
	button.add_theme_constant_override("icon_max_width",17)
