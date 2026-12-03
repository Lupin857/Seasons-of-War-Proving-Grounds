extends SceneTree

const Rules = preload("res://shop_rules.gd")
const Draft = preload("res://mobilize_draft.gd")
const Rival = preload("res://rival_formation.gd")
var failures := 0

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, message: String) -> void:
	print("PASS " if ok else "FAIL ",message)
	if not ok: failures += 1

func run() -> void:
	for raid in [false,true]:
		var rules := Rules.new()
		rules.setup(raid,not raid,73,true,not raid)
		for turn in 32:
			if rules.g.done: break
			var action := await Rival.shop_action(rules)
			if action.is_empty() or not rules.act(action).ok:
				failures += 1
				break
		check(rules.g.done,"browser rivals finish the Shop in "+("Raid" if raid else "Standard"))
		for seat in 2:
			var draft := Draft.new()
			var role := ""
			if raid: role="Offense" if seat==int(rules.g.first) else "Defense"
			var player: Dictionary = rules.g.players[seat]
			if not raid: player.miracles.append("Blessed Steel")
			draft.configure(rules.cards,player,role,{})
			var ok := await Rival.choose(rules,draft,seat)
			check(ok and draft.lock_error().is_empty(),"formation search returns a legal lineup for seat %d" % seat)
			check(draft.deck.all(func(u): return not u.has("gear") or u.gear is String),"unequipped cards have no gear attachment")
	for target in [4,5]:
		var rules := Rules.new()
		rules.setup(false,false,73)
		rules.g.target=target
		var action := await Rival.shop_action(rules)
		check(not action.is_empty() and rules.act(action).ok,"first-to-%d rival has a playable action" % target)
	quit(failures)
