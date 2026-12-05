@abstract
extends "res://scripts/skills/regiment_skill.gd"

const Ranged = preload("res://scripts/regiments/ranged_regiment.gd")

var regiment: Ranged:
	get: return owner() as Ranged
var phase_started_at := 0.0
var ready_at := 0.0


func can_start() -> String:
	if regiment.active_skill:
		return "施放中"
	if cooldown_left() > 0.000001:
		return "%s %.1fs" % [display_name, cooldown_left()]
	if not regiment.can_spend_volley(int(params.cost)):
		return "备弹不足"
	if formation.living_count == 0:
		return "没有可施放的单位"
	return ""


func cooldown_left() -> float:
	return maxf(0.0, ready_at - host.clock)


func status_text() -> String:
	if cooldown_left() > 0.0:
		return "%.1fs" % cooldown_left()
	if not regiment.can_spend_volley(int(params.cost)):
		return "备弹不足"
	if regiment.active_skill and regiment.active_skill != self:
		return "施放中"
	return "就绪"


func begin(next: StringName) -> void:
	enter(next)
	phase_started_at = host.clock
	regiment.begin_volley(params.cost)


func transition(next: StringName, previous_duration: float) -> void:
	enter(next)
	phase_started_at += previous_duration
	phase_age = host.clock - phase_started_at
