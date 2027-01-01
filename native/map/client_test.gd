extends SceneTree
## Main-thread projection, read-only threaded choice, and stale answer guards.
const Client = preload("res://client.gd")
const State = preload("res://map/game_state.gd")
const SEED := 538733
var client := Client.new()

class FailedProjection extends "res://client.gd":
	func refresh() -> bool:
		return revision == 0 and super.refresh()

func collect() -> Array:
	while client.choice_running(): await process_frame
	return client.finish_choice()

func exercise() -> String:
	var fault := FailedProjection.new()
	if not fault.open(SEED) or fault.apply(0,["draft",0]) or not fault.is_faulted(): return "mirror fault"
	if fault.revision != 1 or fault.step() or fault.begin_choice(1) or fault.open(SEED): return "fault not contained"
	if not fault.close() or fault.is_faulted(): return "fault cleanup"
	var mirror := State.new(10,SEED)
	mirror.cards = {"wrong catalog":{}}
	if client.open(SEED,10,mirror): return "catalog mismatch accepted"
	mirror.cards.clear()
	if not client.open(SEED,10,mirror) or client.open(SEED): return "session ownership"
	if not is_same(client.state,mirror) or mirror.draft.size() != 4: return "initial projection"
	if not client.configure(0,"hard",false,true) or not client.set_capture(true): return "configuration"
	if client.set_capture(false) == false: return "disable capture"
	var before := client.revision
	var draft := mirror.draft.duplicate()
	if client.apply(1,["draft",0]) or client.apply(0,["draft",4294967296]): return "invalid command"
	if client.apply(0,["move",[1.5]]) or client.apply(0,["sell_support",0,"unknown"]): return "bad payload"
	if client.submit_formation(0,[{"map_id":1,"name":"unknown"}]): return "bad fighter"
	if client.enter_battle([[],[]]) or client.next_round(-1,-1) or client.reorder_support(0,0,1): return "wrong phase"
	if client.revision != before or not client.refresh() or mirror.draft != draft: return "invalid mutation"

	if not client.begin_choice(0) or client.begin_choice(0): return "overlapping workers"
	client.cancel_choice()
	var cancelled: Array = await collect()
	if not cancelled.is_empty() or client.commit_choice() or client.revision != before: return "cancelled answer"
	if not client.begin_choice(0): return "stale start"
	if not client.configure(1,"easy"): return "revision advance"
	var stale: Array = await collect()
	if not stale.is_empty() or client.commit_choice() or client.revision != before+1: return "stale answer"

	if not client.begin_choice(0): return "valid start"
	var choice: Array = await collect()
	if choice != ["draft",0] or mirror.draft != draft: return "threaded preview"
	choice[1] = 3
	if not client.commit_choice() or client.commit_choice(): return "single commit"
	if client.revision != before+2 or mirror.draft != draft.slice(1): return "choice alias"
	if not client.choose(0).is_empty() or not client.begin_choice(1): return "turn boundary"
	if not client.close() or not client.finish_choice().is_empty() or client.commit_choice(): return "close in flight"
	if client.state != null or client.refresh(): return "released mirror"
	if not client.open(SEED) or client.revision != 0 or client.state.draft != draft: return "reopen"
	if not client.configure(0,"easy") or not client.step() or client.state.draft.size() != 3: return "new match"
	return ""

func run_test() -> void:
	var failure: String = await exercise()
	if not client.close(): failure += " cleanup"
	if not failure.is_empty():
		printerr("FAIL private client ",failure)
		quit(1)
		return
	print("PASS private client catalog, cancellation, revision guards, threaded choice, cleanup")
	quit()

func _initialize() -> void:
	call_deferred("run_test")
