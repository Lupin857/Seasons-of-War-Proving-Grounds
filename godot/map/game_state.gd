extends RefCounted

const Board = preload("res://map/board_state.gd")
const Player = preload("res://map/player_state.gd")

var draft := []
var order_art := {}
var cards := {}
var combat := {}
var players := [Player.create(), Player.create()]
var board := Board.new(players)
const Market = preload("res://map/market.gd")
var market := Market.new()
var workshop_buys := 0
var produce_moves := 0
var pack_route := {}
var deployment := {}
var effect_log := []
var round_number := 0
var target := 10
var first := 0
var active := 0
var phase := "planning"
var order := {}
# Public counts include face-down placements and unplayed orders together.
var unrevealed_orders := [{}, {}]
var battle := {}
# Public face observations by army owner. Rules never use them to decide outcomes.
var sightings := [[], []]
# Multiset of public-row purchases still known to be spare.
var seen_gear := [[], []]
var scores := [0, 0]
var round_points := []
var winner := -1
var note := ""
var rng := RandomNumberGenerator.new()

func _init(goal: int, seed_value: int) -> void:
	target = goal
	if seed_value == 0: rng.randomize()
	else: rng.seed = seed_value
