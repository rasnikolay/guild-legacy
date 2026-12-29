extends "res://features/actors/actor.gd"

const SHELL := preload("res://features/actors/carapace.svg")
const INK := Color("#110e1b")
const FEET := [Vector2(11, 17), Vector2(17.5, 6), Vector2(17, -6), Vector2(11, -17)]
const KNEES := [Vector2(8, 10), Vector2(13, 4), Vector2(12, -3), Vector2(9, -9)]


func _draw() -> void:
	var cycle := _phase * TAU
	var walking := _action == "walk"
	var breath := sin(cycle) if _action == "idle" else 0.0
	var prepare := 0.0
	var bite := 0.0
	var recoil := 0.0
	var fold := 0.0
	var size := 1.0
	match _action:
		"windup":
			var launch := 0.95 * smoothstep(0.68, 1.0, _phase)
			prepare = smoothstep(0.0, 0.56, _phase) * (1.0 - launch)
			bite = launch
		"strike":
			bite = 1.0 - smoothstep(0.06, 1.0, _phase)
		"hit":
			recoil = sin(PI * sqrt(_phase))
			fold = 0.66 * recoil
		"fall":
			recoil = smoothstep(0.0, 0.2, _phase)
			fold = smoothstep(0.08, 0.65, _phase)
			size = 1.0 - smoothstep(0.55, 1.0, _phase)
			if size < 0.035:
				return

	var step := sin(cycle) if walking else 0.0
	var offset := 8 * bite - 4.5 * prepare - 5.5 * recoil
	var elevation := 4 + 0.6 * breath + 0.7 * absf(step) + 3 * prepare - 2 * fold
	var ground := _forward * offset + _right * (step + recoil * 2)
	var body := ground + Vector2.UP * elevation * size
	_shadow(ground + Vector2(1.5, 2), 14 * size, 8.5 * size, size)
	for pair: int in range(4):
		# Alternate diagonal sets of four, leaving four feet on the floor.
		var gait := cycle + PI * (pair % 2)
		for side: float in [-1.0, 1.0]:
			var stride := side * sin(gait) if walking else 0.0
			var lift := maxf(0.0, side * cos(gait)) if walking else 0.0
			var foot: Vector2 = FEET[pair]
			var knee: Vector2 = KNEES[pair]
			foot.y += stride * 2.8
			knee.y += stride * 1.5
			if pair == 0:
				foot += Vector2(3.0 * prepare - 5 * bite, 8 * bite - 2 * prepare)
				knee += Vector2(2 * prepare - 3 * bite, 3 * bite)
				lift += 2.5 * prepare
			var root := body + (_right * side * 4 + _forward * (5.5 - 3 * pair)) * size
			var joint := body + (_right * side * knee.x + _forward * knee.y) * size
			joint += Vector2.UP * (2.5 + lift + breath * 0.4) * size
			var toe := (_right * side * foot.x + _forward * foot.y - Vector2.DOWN * lift * 3) * size
			toe = toe.lerp(body - _right * side * 2 * size, fold)
			joint = joint.lerp(root + _right * side * 4 * size, fold * 0.82)
			_leg(root, joint, toe, size)

	var gap := 3 + prepare * 2 - bite * 1.7
	for side: float in [-1.0, 1.0]:
		var jaw := body + (_forward * 7 + _right * side * gap) * size
		var fang := jaw + (_forward * (4 + bite * 2) - _right * side * 1.3) * size
		_stroke(jaw, fang, 3 * size, 0.6 * size, INK)
		_stroke(jaw, fang, 1.7 * size, 0.3 * size, Color("#f0af73"))
	var shell_size := Vector2(17 + breath - bite, 24 + bite * 2 - fold * 6)
	var turn := _forward.angle() - PI * 0.5 + step * 0.08 + recoil * 0.33
	_detail(SHELL, body - _forward * 1.5 * size, shell_size * size, turn)
	var abdomen := body - _forward * 6 * size
	draw_arc(abdomen, 6 * size, 3.35, 4.65, 8, Color("#b09ca6"), 1.2 * size, true)


func _leg(root: Vector2, joint: Vector2, toe: Vector2, size: float) -> void:
	var ankle := joint.lerp(toe, 0.71) + Vector2.DOWN * 1.2 * size
	_stroke(root, joint, 2.9 * size, 2.4 * size, INK)
	draw_circle(joint, 1.65 * size, INK, true, -1, true)
	_stroke(joint, ankle, 2.7 * size, 1.7 * size, INK)
	_stroke(ankle, toe, 1.9 * size, 0.45 * size, INK)
	var light := Vector2(-0.4, -0.5) * size
	_stroke(root + light, joint + light, 0.8 * size, 1.2 * size, Color("#8d5960"))
	_stroke(joint + light, ankle + light, 1.1 * size, 0.3 * size, Color("#514254"))
	draw_circle(joint + light, 0.85 * size, Color("#d28c55"))
