extends SceneTree

const Unit = preload("res://scripts/unit.gd")
const Stage = preload("res://scripts/stage.gd")
const SkillPose = preload("res://scripts/skill_pose.gd")

# Sample the live rig from the weapon side, using the same keyframes as casts.
const POSES := [
	["raise_base", &"rise", 0.01, 0.0, 1.0],
	["raise_overhead", &"rise", 0.27, 0.0, 1.0],
	["rise_prepare", &"rise", 0.51, 0.0, 1.0],
	["rise_strike", &"rise", 1.0, 0.0, 1.0],
	["cleave_prepare", &"cleave", 0.49, 0.0, 1.0],
	["cleave_strike", &"cleave", 1.0, 0.0, 1.0],
	["spin_prepare", &"spin", 0.46, 0.0, 1.0],
	["spin_strike", &"spin", 1.0, 0.0, 1.0],
	["sweep_prepare", &"sweep", 0.49, 0.0, 1.0],
	["sweep_strike", &"sweep", 1.0, 0.0, 1.0],
	["thrust_prepare", &"thrust", 0.49, 0.0, 1.0],
	["thrust_strike", &"thrust", 1.0, 0.0, 1.0],
	["low_prepare", &"spin_low", 0.48, 0.0, -1.0],
	["low_recovery", &"spin_low", 1.0, 0.57, -1.0],
	["plant_prepare", &"plant", 0.49, 0.0, 1.0],
	["plant_strike", &"plant", 1.0, 0.0, 1.0],
]


func _initialize() -> void:
	_capture.call_deferred()


func _capture() -> void:
	var output := ""
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--output="):
			output = argument.trim_prefix("--output=")
	if output.is_empty() or DirAccess.make_dir_recursive_absolute(output) != OK:
		push_error("Provide a writable --output= path for the skill pose capture")
		quit(1)
		return
	var stage := Stage.new()
	root.add_child(stage)
	stage.build()
	stage.frame(Vector3(0.0, 0.59, 0.19), 2.0, -PI * 0.5, 7.0)
	var hero := Unit.new()
	hero.setup("hero", 100, 0.0)
	root.add_child(hero)
	hero.action = Unit.Action.SKILL
	var measurements: Array[Dictionary] = []
	for sample in POSES:
		hero.skill_pose_key = sample[1]
		hero.skill_pose_phase = sample[2]
		hero.skill_pose_recovery = sample[3]
		hero.skill_pose_side = sample[4]
		hero.skill_pose_settle = hero.skill_pose_key == &"spin_low" or hero.skill_pose_key == &"cleave"
		hero.pose(0.0, 1.0 / 60.0)
		await process_frame
		await RenderingServer.frame_post_draw
		var image := root.get_texture().get_image()
		if image == null or image.save_png(output.path_join(String(sample[0]) + ".png")) != OK:
			push_error("Cannot save skill pose " + String(sample[0]))
			quit(1)
			return
		var tip := hero.weapon_tip()
		var spin := hero.skill_pose_key == &"spin" or hero.skill_pose_key == &"spin_low"
		measurements.append({"pose": sample[0], "blade_tip_y_m": tip.y, "blade_tip_forward_m": tip.z,
			"head_top_m": _head_top(hero.parts.head), "body_height_m": hero.rig.position.y,
			"spin_deg": rad_to_deg(SkillPose.spin_angle(sample[2], sample[3])) if spin else 0.0})
	var file := FileAccess.open(output.path_join("pose_samples.json"), FileAccess.WRITE)
	if file == null:
		push_error("Cannot save skill pose measurements")
		quit(1)
		return
	file.store_string(JSON.stringify({"side_camera_deg": -90, "samples": measurements}, "\t", false) + "\n")
	print("CAPTURED %d live skill poses at -90 degrees" % POSES.size())
	quit(0)


func _head_top(head: MeshInstance3D) -> float:
	var highest := -INF
	for surface in head.mesh.get_surface_count():
		var vertices: PackedVector3Array = head.mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]
		for vertex in vertices:
			highest = maxf(highest, head.to_global(vertex).y)
	return highest
