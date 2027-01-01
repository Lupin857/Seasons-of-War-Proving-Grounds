extends RefCounted

# The three public battlefield meshes travel from the deck to their live
# table anchors. The lower cards are unmarked props, never rules entities.
const L = preload("res://map_lab/layout.gd")
const BACK := "res://art/map/prints/battlefield.png"
const PITCH := L.TileStock.FIELD_THICKNESS + 0.001
const MID := L.TileStock.FACE_Y - L.TileStock.FIELD_THICKNESS * 0.5
const REMAINDER := 3
var host
var cards: Array[MeshInstance3D] = []
var homes: Array[Transform3D] = []
var backs: Array[Material] = []
var props: Array[MeshInstance3D] = []
var button
var was_visible := false
static var reverse: ShaderMaterial

static func _print(card: MeshInstance3D) -> ShaderMaterial:
	if reverse: return reverse
	reverse = card.get_surface_override_material(1).duplicate()
	var ink: Texture2D
	if ResourceLoader.exists(BACK):
		ink = load(BACK)
	else:
		# A source launch can precede the editor's first texture import.
		var image := Image.load_from_file(BACK)
		if image == null: return reverse
		image.generate_mipmaps()
		ink = ImageTexture.create_from_image(image)
	reverse.set_shader_parameter("print_art",ink)
	return reverse

func setup(s) -> void:
	clear()
	host = s
	for i in 3:
		var card: MeshInstance3D = s.field_cards[i].mesh
		cards.append(card)
		homes.append(card.transform)
		backs.append(card.get_surface_override_material(1))
		card.set_surface_override_material(1,_print(card))
	for i in REMAINDER:
		var prop: MeshInstance3D = s.board.place_battlefield(s.field_cards[0].rect,s.rules.state.board.fields[0].art)
		prop.set_surface_override_material(0,reverse)
		prop.set_surface_override_material(1,reverse)
		prop.get_node("ContactShadow").visible = i == 0
		props.append(prop)
	button = s.table_bell.button
	was_visible = is_instance_valid(button) and button.visible
	if not is_instance_valid(button):
		s.table_bell.build(s,"",false,Callable())
		button = s.table_bell.button
	button.age = 1.0


# Keep the actual middle of the cardboard on the arc. Field stock grows
# down from the print, so its local origin is above the geometric centre.
func _pose(mesh: MeshInstance3D, at: Vector3, turn: Basis) -> void:
	var up := turn.y
	mesh.transform = Transform3D(turn*homes[0].basis,at + (Vector3.UP-up)*MID)
	mesh.get_node("ContactShadow").position.y = MID - 0.003*up.y

# Absolute milliseconds allow different flights to overlap and stay
# continuous when jumping to a specific frame or changing a single timer.
func sample(deal: float,flip: float,bell: float,cfg: Dictionary) -> void:
	if cards.is_empty() or not is_instance_valid(cards[0]): return
	var dir := 1.0 if cfg.deck_side < 0.5 else -1.0
	var arrival := smoothstep(0,cfg.deck_enter_ms,deal)
	var exit := smoothstep(0,cfg.deck_exit_ms,flip)
	var launch: float = deal-cfg.deck_enter_ms-cfg.deck_pause_ms
	# Leave room for the last card's full width and skid, even after the
	# deck advances twice. Both hands enter from the player's near edge.
	var draw := homes[0 if dir > 0 else 2].origin
	draw.x -= dir*(2.35*L.WORLD_CARD.x+cfg.deal_skid+2.0*cfg.deck_stride)
	draw.z -= 0.19
	draw.y += cfg.deck_height
	var base := draw
	var away := 1.0-arrival+exit
	var near_z: float = host.table._project(Vector2(0,host.rendered_size.y),draw.y).z
	base.z = lerpf(draw.z,near_z+L.WORLD_CARD.y*1.3,away)
	base.y += 0.48*away + 0.65*sin(PI*away)
	var stride := float(cfg.deck_stride)*dir
	var step := smoothstep(0,maxf(1,cfg.deal_gap_ms),launch) + smoothstep(cfg.deal_gap_ms,maxf(1,2*cfg.deal_gap_ms),launch)
	base.x += step*stride
	var down := Basis(Vector3.RIGHT,PI)
	var tilt := deg_to_rad(cfg.deck_tilt)*dir
	var rotation := Basis(Vector3.FORWARD,tilt)*down
	var carry := Basis(Vector3.UP,dir*(exit-1.0+arrival)*0.13)*rotation
	for i in props.size():
		var prop := props[i]
		prop.visible = deal > 0 and exit < 1.0
		_pose(prop,base-carry.y*i*PITCH,carry)
	for i in cards.size():
		var card := cards[i]
		card.visible = deal > 0
		# Deal the farthest field first so trajectories never overtake.
		var order := (2-i) if dir > 0 else i
		var age: float = launch-cfg.deal_gap_ms*order
		var level := (REMAINDER+2-order)*PITCH
		if age < 0.0:
			_pose(card,base-carry.y*level,carry)
			continue
		var home := homes[i].origin
		if flip >= 0.0:
			var reveal := smoothstep(0,cfg.flip_ms,flip-i*cfg.flip_gap_ms)
			var angle := (1.0-reveal)*PI
			var rise: float = sin(angle)*(L.WORLD_CARD.y*0.5 + cfg.flip_lift)
			_pose(card,home+Vector3.UP*rise,Basis(Vector3.RIGHT,angle))
			continue
		var t := clampf(age/cfg.deal_ms,0,1)
		var top := draw - rotation.y*level
		if cfg.deal_gap_ms > 0: top.x += stride*order
		var travel := (home-top).slide(Vector3.UP).normalized()
		var settle := clampf((age-cfg.deal_ms)/cfg.deal_land_ms,0,1)
		var contact := home-travel*float(cfg.deal_skid)*pow(1.0-settle,cfg.deal_friction)
		var arc := sin(PI*t)
		var at := top.lerp(contact,1.0-pow(1.0-t,2.0))
		var edge := dir*deg_to_rad(cfg.deal_land_angle)*(1.0-smoothstep(0,0.38,settle))
		# Slide free of the source before banking and descending. The
		# nearest field only clears the deck late in its flight.
		var run := maxf(0.01,absf(contact.x-top.x))
		var clear_at := 1.0-sqrt(maxf(0.0,1.0-2.05*L.WORLD_CARD.x/run))
		var descend := clampf((t-clear_at)/(1.0-clear_at),0.,1.)
		var bank := lerpf(tilt,edge,descend)
		var spin := arc*deg_to_rad(cfg.deal_spin)*dir
		# Keep the leading edge on the table while the trailing edge comes down.
		at.y = lerpf(top.y,contact.y+absf(sin(bank))*L.WORLD_CARD.x,descend)
		at.y += arc*0.7*cfg.deal_height
		at.y += cfg.deal_bounce*sin(PI*clampf((settle-0.38)/0.62,0,1))
		_pose(card,at,Basis(Vector3.UP,spin)*Basis(Vector3.FORWARD,bank)*down)
	_bell(bell,cfg.rock,cfg.bell_lift)

func _bell(progress: float,rock: float,lift: float) -> void:
	if not is_instance_valid(button): return
	button.visible = progress > 0.0
	if not button.visible: return
	host.table_bell._place(host)
	var remaining := 1.0-smoothstep(0.0,0.66,progress)
	button.position.x += (host.rendered_size.x-button.position.x+button.size.x)*remaining
	var carry := clampf(progress/0.72,0,1)
	var wobble := clampf((progress-0.72)/0.28,0,1)
	button.elevation = lift*(0.45+0.55*sin(PI*carry))*(1.0-smoothstep(0.55,1.0,carry))
	button.model.rotation.z = deg_to_rad(rock)*(-sin(PI*carry)*0.7+sin(wobble*TAU*1.3)*pow(1.0-wobble,2))
	button.modulate.a = 1.0

func clear() -> void:
	for i in cards.size():
		var card := cards[i]
		if not is_instance_valid(card): continue
		card.transform = homes[i]
		card.set_surface_override_material(1,backs[i])
		card.get_node("ContactShadow").position.y = L.TileStock.CARD_THICKNESS-L.TileStock.FIELD_THICKNESS
		card.show()
	for prop in props:
		if is_instance_valid(prop):
			prop.hide()
			prop.queue_free()
	if is_instance_valid(button):
		button.elevation = 0.0
		button.model.rotation.z = 0
		button.modulate.a = 1.0
		button.visible = was_visible
		if is_instance_valid(host) and host.is_inside_tree(): host.table_bell._place(host)
	cards.clear()
	homes.clear()
	backs.clear()
	props.clear()
	button = null
	host = null
