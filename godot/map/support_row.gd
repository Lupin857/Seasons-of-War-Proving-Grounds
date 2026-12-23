extends HBoxContainer

signal moved(from_slot: int, to_slot: int)
const Hud = preload("res://game_hud_style.gd")

func build(cards: Dictionary, row: Array, selected: int, viewport: Vector2) -> void:
	alignment = BoxContainer.ALIGNMENT_CENTER
	var width := minf(120, (minf(744, viewport.x - 28) - 36 - 4 * (row.size() - 1)) / row.size())
	var height := minf(width * 1.35, viewport.y * 0.32)
	for slot in row.size():
		var item := Button.new()
		add_child(item)
		Hud.apply(item, "primary" if slot == selected else "surface", true)
		item.custom_minimum_size = Vector2(width, height + 30)
		item.tooltip_text = row[slot]
		item.text = str(slot + 1)
		item.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
		item.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		item.expand_icon = true
		item.icon = load(cards[row[slot]].art)
		item.pressed.connect(_select.bind(selected, slot))

func _select(selected: int, slot: int) -> void:
	moved.emit(selected, slot)
