extends RefCounted

const Stock = preload("res://card_stock.gd")
const Orders = preload("res://map/order_prints.gd")
const UNIT := "res://art/map/prints/unit.png"
const DRIFTER := "res://art/map/prints/drifter.png"
const EQUIPMENT := "res://art/map/prints/equipment.png"
const SUPPORT := "res://art/map/prints/support.png"
const TOKEN := "res://art/map/prints/token.png"

static func category(card: Dictionary) -> String:
	match card.kind:
		"unit": return DRIFTER if card.name == "Drifter" else UNIT
		"gear": return EQUIPMENT
		"support": return SUPPORT
		"token": return TOKEN
	return "oasis-back"

# The same physical print can be rendered on the board, in a pile, or
# during flight. Register by art path only, never by a live card's identity.
static func install(cards: Dictionary, actions: Dictionary) -> void:
	for card in cards.values():
		Stock.reverse_prints[card.art] = category(card)
	for back in [UNIT,DRIFTER,EQUIPMENT,SUPPORT,TOKEN]:
		Stock.reverse_prints[back] = back
	for seat in Orders.PALETTES.size():
		var back := Orders.back(seat)
		Stock.reverse_prints[back] = back
		for action in actions:
			Stock.reverse_prints[Orders.face(seat,action)] = back
