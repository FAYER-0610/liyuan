extends Node3D
## 技能特效 lookdev 台（Claude 用）：游戏默认镜头下按固定时间轴触发 Q/E/T 的特效并截图。
## 运行：Godot --path <proj> res://fx_lab.tscn -- --output=<目录> [--yaw=<度>]

const Unit = preload("res://scripts/unit.gd")
const Stage = preload("res://scripts/stage.gd")
const Fx = preload("res://scripts/skill_fx.gd")

const T_BEATS := [[0.28, &"cleave", 1.0, 2.4], [0.64, &"sweep", 1.0, 2.45], [1.04, &"spin", -1.0, 2.17],
	[1.44, &"thrust", 1.0, 3.1], [1.86, &"rise", -1.0, 2.45], [2.30, &"spin_low", 1.0, 2.65],
	[2.74, &"sweep", -1.0, 2.85], [3.10, &"plant", 1.0, 3.5]]

var stage: Stage
var hero: Unit
var fx: Fx
var units: Array[Unit] = []
var t := 0.0
var output := ""
var events: Array = []
var shots: Array = []
var yaw := 0.0
var pose_side := false


func _ready() -> void:
	for item in OS.get_cmdline_user_args():
		if item.begins_with("--output="):
			output = item.trim_prefix("--output=")
		elif item == "--pose-side=1":
			pose_side = true
		elif item.begins_with("--yaw="):
			yaw = deg_to_rad(float(item.trim_prefix("--yaw=")))
	stage = Stage.new()
	add_child(stage)
	stage.build()
	hero = _spawn("hero", Vector3.ZERO)
	hero.rotation.y = PI
	for i in 12:
		var angle := -PI * 0.5 + (float(i) - 5.5) * 0.24
		var r := 2.6 + 1.3 * float(i % 3)
		var guard := _spawn("wall_guard", Vector3(cos(angle) * r, 0, sin(angle) * r))
		guard.rotation.y = atan2(-guard.position.x, -guard.position.z)
	fx = Fx.new(hero)
	add_child(fx)
	var forward := Vector3.FORWARD
	var at := hero.global_position
	# Q：0.5 s 起手
	_at(0.72, func(): fx.strike(at, forward, &"rise", 1.65, 1.0, "q"))
	_at(1.08, func():
		fx.strike(at, forward, &"cleave", 4.0, 1.0, "q")
		fx.fissure(at, forward, 4.0, 1.5, at + forward * 1.55))
	for s in [["q1_rise", 0.76], ["q2_cleave", 1.12], ["q3_crack", 1.22], ["q4_burn", 1.51], ["q5_burn", 2.06], ["q6_cool", 2.56]]:
		shots.append(s)
	# E：4.0 s 起手
	for k in 6:
		_at(4.05 + 0.06 * k, func(): fx.charge(hero.global_position + Vector3(0.25, 0.9, -0.35)))
	_at(4.36, func(): fx.strike(at, forward, &"spin", 2.0, 1.0, "e"))
	_at(4.86, func(): fx.strike(at, forward, &"spin_low", 2.6, -1.0, "e"))
	for s in [["e1_charge", 4.3], ["e2_spin_a", 4.43], ["e3_spin_b", 4.51], ["e4_low_a", 4.93], ["e5_low_b", 5.02], ["e6_low_c", 5.19]]:
		shots.append(s)
	# T：8.0 s 起手
	for beat in T_BEATS:
		var pose: StringName = beat[1]
		var side: float = beat[2]
		var reach: float = beat[3]
		_at(8.0 + float(beat[0]), func(): fx.strike(at, forward, pose, reach, side, "t"))
	for k in 45:
		_at(11.15 + 0.045 * k, func(): fx.aura(smoothstep(0.0, 0.52, 2.0 - 0.045 * k)))
	for s in [["t1_cleave", 8.33], ["t2_sweep", 8.71], ["t3_spin", 9.11], ["t4_thrust", 9.56], ["t5_rise", 9.91],
			["t6_spin_low", 10.37], ["t7_sweep", 10.81], ["t8_burst_a", 11.14], ["t8_burst_b", 11.24],
			["t8_burst_c", 11.45], ["t9_aura_a", 11.9], ["t9_aura_b", 12.7]]:
		shots.append(s)
	if not output.is_empty():
		DirAccess.make_dir_recursive_absolute(output)


func _spawn(key: String, at: Vector3) -> Unit:
	var unit := Unit.new()
	unit.setup(key, 100, randf() * TAU)
	add_child(unit)
	unit.position = at
	units.append(unit)
	return unit


func _at(time: float, action: Callable) -> void:
	events.append([time, action])


func _process(delta: float) -> void:
	t += delta
	if pose_side:
		# 侧面看步战跑与疾跑：0–2 s 普通跑，2–4 s 疾跑。
		var sprinting := t >= 2.0
		hero.foot_sprint_weight = move_toward(hero.foot_sprint_weight, 1.0 if sprinting else 0.0, delta / 0.15)
		hero.advance(delta, 4.93 if sprinting else 3.65)
		stage.follow(hero.global_position, 4.35, PI * 0.5, 8.0, 0.6)
		for s in [["run_a", 1.5], ["run_b", 1.62], ["sprint_a", 3.5], ["sprint_b", 3.62]]:
			if t >= s[1] and t - delta < s[1] and not output.is_empty():
				get_viewport().get_texture().get_image().save_png(output.path_join(s[0] + ".png"))
		if t > 4.0:
			get_tree().quit()
		return
	for unit in units:
		unit.advance(delta, 0.0)
	for i in range(events.size() - 1, -1, -1):
		if t >= float(events[i][0]):
			(events[i][1] as Callable).call()
			events.remove_at(i)
	fx.advance(delta)
	stage.follow(hero.global_position, 4.35, yaw, Stage.PITCH, Stage.FEET_SCREEN_Y)
	for i in range(shots.size() - 1, -1, -1):
		if t >= float(shots[i][1]):
			var name: String = shots[i][0]
			shots.remove_at(i)
			if not output.is_empty():
				get_viewport().get_texture().get_image().save_png(output.path_join(name + ".png"))
	if t > 13.3:
		get_tree().quit()
