extends RefCounted

const MODULES = ["00-runtime-state","01-card-data","02-battle","03-miracles","04-game","05-balance","06-shop","07-ai","08-search","09-learning","10-raid","formation"]
const QJS = "res://rival/qjs.exe"
const QJS_SHA256 = "7b27412de844403545bd151fbe49191b4d5b91a9e15b5db7c863fea54639a82b"

static func choose(rules, draft, seat: int) -> bool:
	var result = await _decide(rules,seat,false)
	if not result is Array: return false
	draft.deck = result
	draft.ready.clear()
	for i in draft.player.miracles.size():
		var miracle: Dictionary = draft.cards[draft.player.miracles[i]]
		if miracle.has("rec") or miracle.has("arm") or miracle.has("tr"): draft.ready.append(i)
	return true

static func shop_action(rules) -> String:
	var query = await _decide(rules,rules.g.turn,true)
	if query is Dictionary:
		for action in rules.actions():
			if action.enabled and query.keys().all(func(key): return action.get(key)==query[key]):
				return action.id
		push_error("Browser rival chose an unavailable action: "+str(query))
	return ""

static func _decide(rules, seat: int, shop: bool):
	var public_state := {}
	for key in ["rival_strength","rival_memory","serial","round","first","first_attacker","target","raid","miracles","battle_miracles","refill","market","decks","discard","scores","bout","raid_points"]:
		if rules.g.has(key): public_state[key] = rules.g[key]
	public_state.players = []
	for player in rules.g.players:
		var visible := {}
		for key in ["owned","caravan","water","roster","formations","raid_spent","miracles"]:
			if player.has(key): visible[key] = player[key]
		if shop:
			for key in ["passed","altar","writ","writ_ids","base_used","workshop_used","field_used","favor","fence_used","armed","transferred","bought","blessings","frozen"]:
				visible[key] = player[key]
			if public_state.players.size()==seat: visible.peek=player.peek
		public_state.players.append(visible)
	# Thinking must not advance the deck RNG or change the next physical deal.
	var next_seed := hash([rules.rng.state,rules.g.round,seat,public_state.players])
	var generation := 3 if rules.g.raid else clampi(int(rules.g.get("target",3)),3,5)
	var weights := "genome.json" if generation==3 else "genome-%d.json" % generation
	var request := {
		"match":public_state,
		"seat":seat,
		"shop":shop,
		"seed":next_seed,
		"genome":JSON.parse_string(FileAccess.get_file_as_string("res://rival/"+weights)),
		"catalog":JSON.parse_string(FileAccess.get_file_as_string("res://catalog.json")),
	}
	var data := JSON.stringify(request,"",false)
	var sources := PackedStringArray()
	for module in MODULES:
		sources.append(FileAccess.get_file_as_string("res://rival/"+module+".js"))
	var code := "\n;\n".join(sources)
	var tree := Engine.get_main_loop() as SceneTree
	var response: String
	if OS.has_feature("web"):
		response = await _search_web(tree,code,data)
	else:
		var thread := Thread.new()
		if thread.start(_search_native.bind(code,data))!=OK: return false
		while thread.is_alive(): await tree.process_frame
		response = thread.wait_to_finish()
	var parsed = JSON.parse_string(response) if not response.is_empty() else null
	if not parsed is Dictionary or not parsed.has_all(["decision","memory"]): return null
	rules.g.rival_memory = parsed.memory
	return parsed.decision

static func _search_web(tree: SceneTree, code: String, data: String) -> String:
	JavaScriptBridge.eval("""window.oasisStartFormation = function(code,data) {
		const job={done:false,result:''};
		const entry=';onmessage=e=>postMessage(JSON.stringify(rivalDecision(JSON.parse(e.data))))';
		const url=URL.createObjectURL(new Blob([code,entry],{type:'text/javascript'}));
		const worker=new Worker(url);
		function finish(result){job.result=result;job.done=true;worker.terminate();URL.revokeObjectURL(url)}
		worker.onmessage=e=>finish(e.data);
		worker.onerror=e=>{console.error(e.message);finish('')};
		worker.postMessage(data);
		return job;
	}""",true)
	var job = JavaScriptBridge.get_interface("window").oasisStartFormation(code,data)
	if job==null: return ""
	while not job.done: await tree.process_frame
	return str(job.result)

static func _search_native(code: String, data: String) -> String:
	# Each invocation owns its input and program, including concurrent game windows.
	var base := OS.get_temp_dir().path_join("oasis-formation-"+ResourceUID.id_to_text(ResourceUID.create_id()).trim_prefix("uid://"))
	if DirAccess.make_dir_absolute(base)!=OK: return ""
	var result := _run_search_files(base,code,data)
	for filename in ["qjs.exe","state.json","formation.js"]:
		var disposable := base.path_join(filename)
		if FileAccess.file_exists(disposable): DirAccess.remove_absolute(disposable)
	DirAccess.remove_absolute(base)
	return result

static func _run_search_files(base: String, code: String, data: String) -> String:
	var path := base.path_join("formation.js")
	var input_path := base.path_join("state.json")
	var runner := "qjs"
	var program := FileAccess.open(path,FileAccess.WRITE)
	var input := FileAccess.open(input_path,FileAccess.WRITE)
	if program==null or input==null: return ""
	program.store_string(code+"\n;console.log(JSON.stringify(rivalDecision(JSON.parse(std.loadFile(scriptArgs[1])))));")
	input.store_string(data)
	program.close()
	input.close()
	if OS.get_name()=="Windows":
		runner = base.path_join("qjs.exe")
		var binary := FileAccess.open(runner,FileAccess.WRITE)
		if binary==null: return ""
		binary.store_buffer(FileAccess.get_file_as_bytes(QJS))
		binary.close()
	var output := []
	var exit_code := -1
	if OS.get_name()!="Windows" or FileAccess.get_sha256(runner)==QJS_SHA256:
		exit_code=OS.execute(runner,["--std",path,input_path],output,true,false)
	if exit_code!=0:
		push_error("Browser rival search failed: "+"".join(output))
		return ""
	return "".join(output).strip_edges()
