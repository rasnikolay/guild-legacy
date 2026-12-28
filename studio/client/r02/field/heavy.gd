extends "res://actors/c/actor.gd"

const SAMARA := preload("res://r02/field/beast/samara.svg")
const SLUICE := preload("res://r02/field/beast/sluice.svg")
const LOCK := preload("res://r02/field/beast/lock.svg")
const BOSS := preload("res://r02/field/beast/boss.svg")
const Mantle := preload("res://r02/field/mantle.gd")
var habitat := 0
var crowned := false
var unfold := 0.0
var first_fold := false
var overhand := false
var break_elapsed := -1:
	set(value):
		if break_elapsed != value:
			break_elapsed = value
			queue_redraw()
var _spread := 0.0
var _fold := 0.0
var _chest_offset := Vector2.ZERO


func _motion() -> Motion:
	var m := super._motion()
	_chest_offset = Vector2.ZERO
	if _action == "cover":
		# The shield already paid for this blow. Sink into both feet.
		# Do not replay a recoil or bring back a shield that just broke.
		var compression := 1.0 - smoothstep(0.10, 0.78, _phase)
		m.press = compression
		m.buckle = 0.44 * compression
		m.rattle = -0.46 * sin(TAU * _phase) * compression
	elif _action == "windup":
		# Shoulders rise after the knees flex. Release the weight before
		# the palm reaches the authored strike point.
		var sink := smoothstep(0.02, 0.39, _phase) * (1.0 - smoothstep(0.47, 0.82, _phase))
		if overhand:
			# Buckle widens the feet even when planted. Compress the torso
			# instead, then unwind the shoulder before the palm lands.
			m.press = 1.6 * sink
			m.rattle = -_forward.x * 1.28 * m.gather
		else:
			m.buckle = 0.72 * sink
	elif _action == "strike":
		if overhand:
			# Strike starts on the confirmed contact. Keep the palm on its
			# authored path: press also moves the hand, so sink the shell alone.
			_chest_offset.y = 4.5 * (1.0 - smoothstep(0.16, 0.68, _phase))
			m.rattle = _forward.x * 0.84 * m.press
			m.press *= 1.6
		else:
			m.buckle = 0.32 * m.press
	elif _action == "fall":
		m.rattle = 0.54 * sin(PI * smoothstep(0.53, 0.86, _phase))
	# Only an observed break can twist the shoulders back. Its clock
	# stays independent of a simultaneous downward stroke.
	if break_elapsed >= 0 and not _guard and _action != "fall":
		var release := 1.0 - smoothstep(3.0, 13.0, float(break_elapsed))
		var away := release if _forward.x < 0.0 else -release
		_chest_offset.x = 4.0 * away
		m.rattle += 1.4 * away
	_spread = m.gather - 0.5 * m.drive
	_fold = m.drop
	return m


func _leg(hips: Vector2, side: float, m: Motion) -> void:
	if _action != "walk":
		super._leg(hips, side, m)
		return
	# Entry covers 210 screen pixels in three cycles. Project the base
	# stance only. The stride must cancel the full screen-space translation.
	var phase := fposmod(_phase + (0.25 if side > 0 else 0.75), 1.0)
	var swing := smoothstep(0.50, 1.0, phase)
	var lift := sin(PI * swing)
	var sole := (_right * side * 11.0 - _forward * 14.0) * PLANE
	sole += _forward * ((0.25 - phase + swing) * 70.0 / scale.x)
	var socket := hips + _right * PLANE * (side * 9.0)
	var heel := sole + Vector2.UP * (4.0 + 6.4 * lift)
	var knee := socket.lerp(heel, 0.42) + (_right * (side * 6.5) + _forward * 4.0) * PLANE
	knee.y -= 4.5 * lift
	_shadow(sole, 8.5, 3.5, 0.88 - lift * 0.66)
	_link(socket, knee, 15, 13)
	_link(knee, heel, 11, 8)
	_detail(JOINT, knee, Vector2(15, 15), 0.2 * side)
	draw_circle(heel, 5.5, INK)
	var toes := _forward.rotated(0.41 * side)
	for digit: float in [-1.0, 0.0, 1.0]:
		var root := heel + toes.orthogonal() * PLANE * (digit * 3.5)
		var tip := root + toes * PLANE * (9 - absf(digit)) + Vector2.DOWN * (2 - 3 * lift)
		_stroke(root, tip, 6, 2, INK)
		_stroke(root + Vector2.UP, tip, 4, 1, Color("#6a6470"))
		_stroke(root.lerp(tip, 0.56), tip, 2.5, 0.55, Color("#c1926c"))


func _arm(chest: Vector2, side: float, lead: bool, m: Motion) -> void:
	# The striking shoulder follows through while the far arm braces.
	# The base rig derives the palm and its shadow from the ground.
	chest += _chest_offset * Vector2(1.0, 1.4 if lead else 0.6)
	super._arm(chest, side, lead, m)


func _head(chest: Vector2, m: Motion, roll: float) -> void:
	super._head(chest + _chest_offset, m, roll)


func _detail(texture: Texture2D, at: Vector2, size: Vector2, angle: float = 0.0) -> void:
	if texture == BASE or texture == COVER:
		at += _chest_offset
	if texture == BASE:
		Mantle.paint(self, habitat, at, (_forward * PLANE).rotated(angle), _spread, _fold, true)
		if crowned:
			# Dried seed bracts on the shoulders survive the loss of the shell.
			for side: float in [-1, 1]:
				var root := at + Vector2(12 * side, -9).rotated(angle)
				draw_set_transform(root, angle - side * (0.76 - _fold * 0.6), Vector2(side, 1))
				draw_texture_rect(SAMARA, Rect2(-4, -9, 27, 18), false, Color("#f1ac64"))
			draw_set_transform(Vector2.ZERO)
	super._detail(texture, at, size, angle)
	if texture != COVER:
		return
	if habitat == 7:
		# The two riveted halves belong to the shield. The keel behind
		# the shoulders remains part of the unarmoured silhouette.
		for side: float in [-1, 1]:
			draw_set_transform(at, angle + side * (0.25 + 0.13 * _spread), Vector2(side, size.y / 38.0))
			draw_texture_rect(Mantle.KEEL, Rect2(-4, -15, 29, 30), false)
		draw_set_transform(Vector2.ZERO)
	elif habitat in [8, 9]:
		draw_set_transform(at, angle, Vector2(1, size.y / 38.0))
		draw_texture_rect(LOCK, Rect2(-24, -16, 48, 32), false)
		draw_set_transform(Vector2.ZERO)
	elif habitat in [3, 4]:
		draw_set_transform(at, angle, Vector2(1, size.y / 38.0))
		if habitat == 3:
			draw_texture_rect(Mantle.SPAR, Rect2(-23, -18, 46, 36), false)
		else:
			draw_texture_rect(Mantle.SPINDLE, Rect2(-18, -18, 36, 36), false)
		draw_set_transform(Vector2.ZERO)
	elif habitat == 5:
		draw_set_transform(at, angle, Vector2(1, size.y / 38.0))
		draw_texture_rect(Mantle.FLINT, Rect2(-25, -18, 50, 36), false)
		draw_set_transform(Vector2.ZERO)
	elif habitat == 2:
		if first_fold:
			unfold = 1.0
			first_fold = false
		var opening := unfold
		for side: float in [-1, 1]:
			var hinge := at + Vector2(side * 7.0, -3.0) * opening
			var turn := angle + side * (0.32 + 0.12 * _spread - 0.88 * opening)
			draw_set_transform(hinge, turn, Vector2(side, size.y / 38.0))
			draw_texture_rect(SAMARA, Rect2(-5, -12, 32, 24), false)
			if opening > 0.0:
				draw_arc(Vector2(5, 0), 23, -0.61, 0.61, 10, Color(0.65, 0.96, 1.0, opening), 3, true)
		draw_set_transform(Vector2.ZERO)
	elif habitat == 0:
		draw_set_transform(at, angle, Vector2(1, size.y / 38.0))
		draw_texture_rect(SLUICE, Rect2(-23, -18, 46, 36), false)
		draw_set_transform(Vector2.ZERO)
	elif habitat == 1:
		# This ridge belongs to the removable shield, never the exposed torso.
		draw_set_transform(at, angle, Vector2(1, size.y / 38.0))
		draw_texture_rect(BOSS, Rect2(-20, -14, 40, 28), false)
		draw_set_transform(Vector2.ZERO)
	elif habitat == 6:
		# This boss is fixed to the shield layer and leaves with the shield.
		draw_set_transform(at + Vector2(5, 0).rotated(angle), angle, Vector2(1, size.y / 38.0))
		draw_circle(Vector2.ZERO, 10.5, INK)
		draw_arc(Vector2.ZERO, 8.5, 0, TAU, 22, WARM, 2.4, true)
		draw_circle(Vector2.ZERO, 5.2, RUST)
		draw_arc(Vector2.ZERO, 4.3, -PI, -0.5, 9, Color("#fff1c1"), 2, true)
		draw_set_transform(Vector2.ZERO)
