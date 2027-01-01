extends RefCounted
## Offline synthetic positions only. No game state, IDs, seeds or hidden orders.
static func emit(fixture: String, seat: int, ai, chosen: Array, start: int, offers := []) -> void:
	var branches := []
	var ms := (Time.get_ticks_usec()-start)/1000.0
	for item in ai.last_report:
		var a: Array = item.action
		var label := ""
		match a[0]:
			"plan", "reveal":
				var site: String = "Home" if a.back() >= 3 else ["Crossing","Centre","Far field"][a.back()]
				label = ("Reveal" if a[0] == "reveal" else str(a[1])) + " at " + str(site)
			"buy": label = "Buy " + str(offers[a[1]])
			"pass": label = "Finish shop"
			_: label = str(a[0]).capitalize()
		var b := {"label":label,"chosen":a == chosen,"finalist":item.get("finalist",item.deep > 0)}
		for key in ["screen_wins","screen_samples","screen_terminal","deep","deep_wins","deep_terminal","probe_hits","probe_trials"]:
			b[key] = int(item.get(key,0))
		branches.append(b)
	print("OASIS_DECISION ", JSON.stringify({"fixture":fixture,"seat":seat,"budget":ai.budget_multiplier,"ms":ms,"branches":branches}))
