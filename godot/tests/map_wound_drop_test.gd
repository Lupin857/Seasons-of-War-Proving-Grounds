extends SceneTree

const Wounds = preload("res://battle_wounds.gd")
const Presets = preload("res://map/tabletop_defaults.gd")
class Host extends Control:
	var hover_preview: Dictionary
	var table: Dictionary
var failures := 0

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, message: String) -> void:
	if not ok:
		printerr("FAIL: ",message)
		failures += 1
func run() -> void:
	var screen := Host.new()
	root.add_child(screen)
	var settings: Dictionary = Presets.tabs.Battle.duplicate()
	var wind := preload("res://map/sand_wind.gd").new()
	var cam := Camera3D.new()
	screen.add_child(wind)
	screen.add_child(cam)
	cam.position.z = 10.
	screen.table = {"cam":cam}
	screen.hover_preview = {"tuning":{"battle":settings,"timings":Presets.tabs.Sand},"view":{"wind":wind}}
	var card := MeshInstance3D.new()
	screen.add_child(card)
	card.set_meta("wound_seed",8823)
	card.set_meta("wound_poses",{})
	var layer := Wounds.new()
	layer.map_screen = screen
	layer.battle_meshes = {7:card}
	screen.add_child(layer)
	layer.setup(7,Vector2(180,252),0)
	layer.set_counts(0,3,0.0,1.0)
	var sim := layer.drop_world
	check(layer.blocks_playback(), "Wait for first contact")
	check(sim.get_child_count()==4, "One floor and three bodies")
	check(sim.get_child(0).get_child_count()==1, "No side walls")
	var old := sim.blocks[0]
	for i in 100:
		await physics_frame
		if not layer.blocks_playback(): break
	check(sim.contacted and layer.animated and not layer.blocks_playback(),"Impact unlocks playback before sleep")
	layer.set_counts(3,5,0.02,1.0)
	for i in 6: await physics_frame
	check(layer.drop_world==sim and sim.blocks.size()==5 and sim.blocks[0]==old,"Second hit preserves live bodies")
	check(layer.blocks_playback(),"Second hit waits for its own impact")
	for i in 480:
		await physics_frame
		if not layer.animated: break
	check(not layer.animated and layer.settled.size()==5,"Live cubes sleep without a deadline")
	for pose in layer.settled:
		check(pose.origin.y >= 0.42 and pose.origin.y < 5.0,"Rest on the card or a pile")
	var landed := layer.cubes[2].mesh.transform as Transform3D
	check(layer.cubes[2].mesh.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,"Physical cubes cast in Map")
	var contact: ShaderMaterial = layer.cubes[2].shadow.material_override
	check(contact.get_shader_parameter("axes").is_equal_approx(layer.settled[2].basis),"Shadow follows the cube's resting orientation")
	check(contact != layer.cubes[1].shadow.material_override,"Each cube projects its own footprint")
	settings.cube_shadow = 0.0
	settings.cube_wear = 1.5
	layer._finish_changed()
	check(contact.get_shader_parameter("strength") == 0.0 and layer.wood.get_shader_parameter("wear") == 1.5,"F6 updates resting wood and shadows in place")
	settings.cube_shadow = 1.0
	settings.cube_wear = 1.0
	layer._finish_changed()
	layer.set_counts(5,5,0.0,1.0)
	check(layer.cubes[2].mesh.transform.is_equal_approx(landed),"Redraw preserves resting pose")
	layer.set_counts(5,3,0,1)
	layer.draw_at(0.11)
	var removed: ShaderMaterial = layer.cubes[4].shadow.material_override
	check(removed.get_shader_parameter("progress") > 0.0 and not contact.get_shader_parameter("progress"),"Only departing contacts erode")
	check(layer.erosion.clouds.size()==2,"Only removed cubes emit 3D grains")
	wind.track(Vector2.ZERO,.016,Presets.tabs.Sand)
	wind.track(Vector2(100,50),.016,Presets.tabs.Sand)
	for cloud in layer.erosion.clouds:
		check(cloud.draw_pass_1 is QuadMesh and cloud.process_material.get_shader_parameter("breeze").length()>0.,"Soft grains share Mirage airflow")
		check(cloud.get_parent()==screen and cloud.process_material.get_shader_parameter("progress")>0,"Independent cloud follows erosion progress")
	layer.draw_at(2)
	check(layer.count==3 and not layer.blocks_playback(),"Healing releases remaining cubes without blocking combat")
	settings.cube_density = 0.
	layer.set_counts(3,2,0,1)
	layer.draw_at(.11)
	check(layer.erosion.clouds.is_empty(),"No emission at zero density")
	layer.draw_at(2)
	layer.set_counts(5,5,0,1)
	check(removed.get_shader_parameter("progress") == 0.0 and layer.cubes[4].mesh.material_override == layer.wood,"Replaying a healed hit restores wood and contact")
	settings.cube_drift = 0
	settings.cube_tumble = 0
	settings.cube_edge_drag = 0
	settings.cube_height = 10
	layer.set_counts(5,6,0,1)
	var fresh := layer.drop_world.blocks.back() as RigidBody3D
	check(fresh.linear_velocity.is_zero_approx() and fresh.angular_velocity.is_zero_approx(),"F6 vertical drop")
	check(fresh.position.y >= 10.0,"F6 height")
	layer.set_counts(5,5,0,1)
	await process_frame
	check(not is_instance_valid(fresh),"Seek releases live physics")
	screen.queue_free()
	await process_frame
	if failures == 0: print("PASS: live damage, overlapping hits, contact, sleep, F6 and redraw")
	quit(1 if failures else 0)
