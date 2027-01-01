extends RefCounted

# Public match metadata only. Never serialize rules.state or a deck.
var repo := ""
var archive := ""
var last_dir := ""
var waiting := false
var started := 0
var build := "editor"

const Presets = preload("res://map/tabletop_defaults.gd")

# Only the explicit F6 action supplies slider values here. Never parse or
# apply user-authored feedback, archived reports, or bridge responses.
func save_tab(tab: String, values: Dictionary) -> bool:
	var path := repo.path_join("godot").path_join(Presets.FILE)
	var disk := Presets.read(path)
	if not disk.has(tab) or not Presets.tabs.has(tab): return false
	if disk[tab].size() != values.size() or values.is_empty(): return false
	for key in values:
		if not disk[tab].has(key) or not Presets.tabs[tab].has(key): return false
		if not (values[key] is float or values[key] is int) or not is_finite(values[key]): return false
	if disk[tab] != values:
		var original := disk.duplicate(true)
		disk[tab] = values
		var tmp := path + "." + str(OS.get_process_id()) + ".tmp"
		var file := FileAccess.open(tmp,FileAccess.WRITE)
		if not file: return false
		file.store_string(JSON.stringify(disk,"  ",false) + "\n")
		file.close()
		if Presets.read(tmp) != disk or Presets.read(path) != original or DirAccess.rename_absolute(tmp,path) != OK:
			DirAccess.remove_absolute(tmp)
			return false
		if Presets.read(path) != disk: return false
	Presets.tabs[tab].merge(values,true)
	return true

func _init(root := ""):
	repo = root
	if repo.is_empty():
		if OS.has_feature("editor"):
			repo = ProjectSettings.globalize_path("res://").replace("\\","/").trim_suffix("/").get_base_dir()
		else:
			repo = OS.get_executable_path().get_base_dir().get_base_dir()
	archive = repo.path_join(".playtest/reports")
	if OS.has_feature("editor"):
		# Source runs can coexist with an older exported playtest.
		for arg in OS.get_cmdline_user_args():
			if arg.begins_with("--oasis-build=dev-"):
				build = arg.trim_prefix("--oasis-build=")
		return
	var version := repo.path_join(".playtest/build.txt")
	if FileAccess.file_exists(version): build = FileAccess.get_file_as_string(version).strip_edges()

func describe(screen, pixels: Vector2i) -> Dictionary:
	var result := {"build":build, "pixels":[pixels.x,pixels.y], "phase":"menu",
		"renderer":RenderingServer.get_current_rendering_method()}
	if is_instance_valid(screen) and screen.rules:
		var state = screen.rules.state
		result.merge({"round":state.round_number, "phase":state.phase, "scores":state.scores.duplicate(),
			"fixture":screen.fixture, "active":state.active}, true)
	return result

func record(message: String, view: Dictionary, frame: Image, send: bool) -> String:
	if waiting: return "Wait for delivery."
	var id := "%d-%d-%d" % [int(Time.get_unix_time_from_system()*1000), OS.get_process_id(), Time.get_ticks_usec()]
	last_dir = archive.path_join(id)
	if DirAccess.make_dir_recursive_absolute(last_dir) != OK: return "Could not create the report folder."
	if frame and frame.save_png(last_dir.path_join("frame.png")) != OK: return "Could not save the screenshot."
	var note := {"message":message, "view":view, "image":frame != null, "recent":[],
		"action":"send" if send else "local", "time":Time.get_datetime_string_from_system(true)}
	var file := FileAccess.open(last_dir.path_join("note.json"),FileAccess.WRITE)
	if not file: return "Could not save the note."
	file.store_string(JSON.stringify(note,"  "))
	file.flush()
	var saved := file.get_error() == OK
	file.close()
	if not saved: return "Saving the report failed."
	if not send: return ""
	var script := repo.path_join("tools/playtest.cjs")
	if not FileAccess.file_exists(script): return "Saved locally. Open the build inside the Oasis checkout."
	var node := OS.get_environment("ProgramFiles").path_join("nodejs/node.exe")
	if not FileAccess.file_exists(node): node = "node.exe"
	if OS.create_process(node, [script, id], false) <= 0: return "Saved locally. Node.js could not start."
	waiting = true
	started = Time.get_ticks_msec()
	return ""

func poll() -> Dictionary:
	if not waiting: return {}
	var path := last_dir.path_join("reply.json")
	if not FileAccess.file_exists(path):
		if Time.get_ticks_msec() - started < 100000: return {}
		waiting = false
		return {"error":"Bridge timed out. Check Node.js and Codex."}
	waiting = false
	var result = JSON.parse_string(FileAccess.get_file_as_string(path))
	if result is Dictionary:
		if result.get("received") == true: return {"received":true}
		if result.has("error"): return {"error":str(result.error)}
	return {"error":"Missing delivery receipt."}
