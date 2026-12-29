extends Node2D

const Member := preload("res://r03/duet/member.gd")
const HOME := Vector2(868, 432)
const CLASH := Vector2(794, 432)
# При взгляде влево ближняя кисть C находится в (-42, -5) + contact_offset.
const PALM := Vector2(-47.5, -26) * 2.1
const INK := Color("0b151d")
const GOLD := Color("ffce79")
const JADE := Color("56cfab")
const RED := Color("f37c61")
const SKY := Color("85cbf6")
const HERO_BAR_WIDTH := 60

@onready var _marker: Node2D = $"../Marker"
@onready var _actors: Node2D = $"../Actors"
@onready var _a = $"../Actors/A"
@onready var _b = $"../Actors/B"
@onready var _enemy = $"../Actors/C"

var members: Array[Member] = [Member.new(), Member.new()]
var count := 0
var enemy: Dictionary
var hp := 0
var shield := 0
var target: Member
var _victim: Member
var _reply_point: Vector2
var _last_strike := 0.0
var _waiting := true
var phase := 0.0


func _ready() -> void:
	_marker.draw.connect(_mark)
	_actors.draw.connect(_draw_links)
	_a.contact_adjustment = -0.15
	_enemy.contact_offset = Vector2(-5.5, -21)


func prepare(frame: Dictionary) -> void:
	_waiting = int(frame.turn) == 0
	enemy = frame.enemy
	_enemy.show()
	var has_a := false
	var has_b := false
	target = null
	_victim = null
	_last_strike = 0.0
	var heroes: Array = frame.heroes
	count = heroes.size()
	var pair: bool = count == 2 and int(heroes[0].attack) > 0 and int(heroes[1].attack) > 0
	for i: int in count:
		var hero: Dictionary = heroes[i]
		var member: Member = members[i]
		var model = _a if hero.role == "a" else _b
		if model == _a:
			has_a = true
		else:
			has_b = true
		if model.has_method("set_shapes"):
			var gear: Dictionary = hero.appearance
			model.set_blade(gear.wide)
			model.set_gear(gear.chest, gear.gloves, gear.boots)
			model.set_shapes(gear.shapes)
		var strike := 2.0
		if not _waiting and int(hero.attack) > 0:
			strike = 0.25 + 0.20 * i if pair else 0.34
			_last_strike = strike
		var receiving: bool = not _waiting and int(hero.slot) == int(frame.previous)
		member.prepare(model, hero, 1 if count == 1 else i * 2, CLASH, strike, receiving)
		if receiving:
			_victim = member
			_reply_point = member.guard + Vector2(26, -52.6)
		if frame.status == "live" and int(hero.slot) == int(frame.target):
			target = member
	_a.visible = has_a
	_b.visible = has_b
	_marker.visible = target != null


func present(t: float) -> void:
	phase = t
	var pending := 0
	for i: int in count:
		var member: Member = members[i]
		member.present(t, _waiting)
		if not _waiting and t < member.strike:
			pending += int(member.data.attack)
	if target != null:
		_marker.position = target.actor.position
	# Пока щит не пробит, вся атака пришлась на него.
	hp = int(enemy.hp)
	if int(enemy.shield) == 0:
		hp = mini(int(enemy.max), hp + pending)
	shield = mini(int(enemy.max_shield), int(enemy.shield) + pending - (hp - int(enemy.hp)))
	_enemy.set_guard(shield > 0)
	_present_enemy(t)
	_actors.queue_redraw()
	queue_redraw()


func _present_enemy(t: float) -> void:
	if _waiting:
		_enemy.position = HOME
		_enemy.pose("idle", t, Vector2.LEFT)
		return
	if t < 0.22:
		var advance := smoothstep(0.0, 0.22, t)
		_enemy.position = HOME.lerp(CLASH, advance)
		_enemy.pose("walk", advance, Vector2.LEFT)
		return
	_enemy.position = CLASH
	if int(enemy.hp) <= 0 and t >= _last_strike:
		_enemy.pose("fall", inverse_lerp(_last_strike + Member.HOLD, 0.94, t), Vector2.LEFT)
		return
	for i: int in count:
		var elapsed: float = t - members[i].strike
		if elapsed >= 0.0 and elapsed < 0.14:
			var age := maxf(0.0, inverse_lerp(Member.HOLD, 0.14, elapsed))
			_enemy.position += Vector2.RIGHT * 12.0 * sin(PI * age)
			_enemy.pose("hit", age, Vector2.LEFT)
			return
	if _victim == null:
		_enemy.position = CLASH.lerp(HOME, smoothstep(0.6, 1.0, t))
		_enemy.pose("idle", t, Vector2.LEFT)
		return
	if t < 0.59:
		_enemy.pose("idle", 0.0, Vector2.LEFT)
		return
	var contact := _reply_point - PALM
	if t < Member.REPLY:
		var windup := inverse_lerp(0.59, Member.REPLY, t)
		_enemy.position = CLASH.lerp(contact, smoothstep(0.04, 0.96, windup))
		_enemy.pose("windup", windup, Vector2.LEFT)
	else:
		var follow := maxf(0.0, inverse_lerp(Member.REPLY + Member.HOLD, 1.0, t))
		_enemy.position = contact.lerp(HOME, smoothstep(0.0, 1.0, follow))
		_enemy.pose("strike", follow, Vector2.LEFT)


# Линия уходит под силуэт, поэтому заканчивается у его контура в любой позе.
func _draw_links() -> void:
	for i: int in count:
		var member: Member = members[i]
		if member.hp <= 0:
			continue
		var start := (member.actor.position + member.bar_end).round()
		var end := Vector2(member.actor.position.x, start.y)
		_actors.draw_line(start, end, INK, 4)
		_actors.draw_line(start, end, JADE, 2)


func _draw() -> void:
	if count == 0:
		return
	for i: int in count:
		var member: Member = members[i]
		var at: Vector2 = member.actor.position
		var point := at + member.bar_end - Vector2(HERO_BAR_WIDTH, 3)
		_bar(point, member.hp, int(member.data.max), JADE, HERO_BAR_WIDTH)
		if not _waiting:
			_flash(member.impact, phase - member.strike, GOLD)
			if int(member.data.heal) > 0 and phase >= Member.RESTORE:
				_heal(at, inverse_lerp(Member.RESTORE, 1.0, phase))
	if _victim != null:
		_flash(_reply_point, phase - Member.REPLY, RED)
	var right: Vector2 = _enemy.position + Vector2(88, -70)
	_bar(right, hp, int(enemy.max), RED)
	if int(enemy.max_shield) > 0:
		_bar(right + Vector2.DOWN * 12, shield, int(enemy.max_shield), SKY)


func _bar(point: Vector2, value: int, maximum: int, tint: Color, width := 88) -> void:
	var track := Rect2(point.round(), Vector2(width, 7))
	draw_rect(track.grow(2), INK)
	draw_rect(track, Color("463942"))
	track.size.x *= clampf(float(value) / maxi(1, maximum), 0.0, 1.0)
	draw_rect(track, tint)
	track.size.y = 2
	draw_rect(track, Color("fff7db80"))


func _mark() -> void:
	for i: int in 4:
		var angle := i * PI * 0.5
		_marker.draw_arc(Vector2.ZERO, 59, angle + 0.10, angle + 1.47, 20, INK, 9.0, true)
		_marker.draw_arc(Vector2.ZERO, 59, angle + 0.10, angle + 1.47, 20, GOLD, 4.5, true)
		var axis := Vector2.from_angle(angle)
		_marker.draw_line(axis * 53, axis * 69, INK, 8, true)
		_marker.draw_line(axis * 53, axis * 69, GOLD, 4, true)


func _flash(at: Vector2, age: float, tint: Color) -> void:
	if age < 0.0 or age >= 0.14:
		return
	var t := age / 0.14
	var fade := 1.0 - smoothstep(0.22, 1.0, t)
	draw_circle(at, 17.0 * fade, Color(tint, 0.35 * fade), true, -1, true)
	draw_circle(at, 7.0 * fade, Color(Color.WHITE, fade), true, -1, true)
	for i: int in 7:
		var ray := Vector2.from_angle(i * TAU / 7.0 + 0.36)
		var distance := 26.0 + 7.0 * (i % 3)
		var end := at + ray * distance * (0.50 + 0.50 * t)
		draw_line(end - ray * 14.0 * fade, end, Color(tint, fade), 3.0, true)


func _heal(at: Vector2, t: float) -> void:
	var fade := 1.0 - smoothstep(0.6, 1.0, t)
	for i: int in 3:
		var point := at + Vector2(-61 - 35 * i, -16 - 26 * t + 14 * (i % 2))
		draw_circle(point, 14, Color(INK, 0.68 * fade), true, -1, true)
		draw_line(point + Vector2.UP * 8, point + Vector2.DOWN * 8, Color(JADE, fade), 4.0)
		draw_line(point + Vector2.LEFT * 8, point + Vector2.RIGHT * 8, Color(JADE, fade), 4.0)
