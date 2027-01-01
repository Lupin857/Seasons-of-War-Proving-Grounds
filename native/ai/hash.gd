extends SceneTree
const Gear = preload("res://map/equipment.gd")

func _initialize() -> void:
	var out := FileAccess.open(ProjectSettings.globalize_path("res://../.playtest/native-map/hash.trace"),FileAccess.WRITE)
	if out == null:
		quit(1)
		return
	var values := [false,true,0,1,-1,4294967295,4294967297,-2147483649,"","Formation","Namak River","é🐪",[],[1,true,"x"],{},{"a":2,"b":true},{"b":true,"a":2}]
	for n in 9: values.append(PackedByteArray([0,255,1,2,3,4,5,6]).slice(0,n))
	var line := [{"name":"Drifter","map_id":-1,"arm":0,"sh":2},{"name":"Master Swordsman","map_id":7,"arm":3,"sh":0},{"name":"Slinger","map_id":2,"arm":0,"sh":0}]
	Gear.assign(line[1],["Katana","Buckler","War Horn"])
	Gear.assign(line[2],["Katana"])
	var actions := [["starter",0],["draft",2],["plan","Mobilize",2],["reveal",1],["deploy",-1],["draw",1],["shift",7,3],["buy",3,-1],["skip"],["sell",4],["sell_support",0,"The Fence"],["pass"],["move",[3,5]],["move",[2,3],[4,5,7,2,3]],["formation",line]]
	for action in actions:
		values.append(action)
		values.append([1,5,action])
	for value in values:
		out.store_line("%d %s" % [hash(value),var_to_bytes(value).hex_encode()])
	for viewer in 2:
		for trial in 256:
			var key := hash([viewer,5,trial])
			for seat in 2:
				var rng := RandomNumberGenerator.new()
				rng.seed = hash([key,seat])
				out.store_line("%d %d %d %d" % [key,rng.seed,rng.randi(),rng.randi_range(0,16)])
	out.store_line("END")
	out.close()
	print("PASS Godot hash oracle ",values.size()," values, 1024 streams")
	quit()
