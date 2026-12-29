extends RefCounted

const Actor := preload("res://features/actors/actor.gd")
const REPLY := 0.75
const RESTORE := 0.87
# Чуть больше одного кадра контакта на ×4 при 60 Гц.
const HOLD := 0.05

# Верхняя, одиночная, нижняя позиции. Конец оружия в strike(0) относительно
# стоп в масштабе сцены. Для A учтена поправка угла клинка -0.15.
const AIM_A := [Vector2(0.871722, 0.49), Vector2(0.965609, -0.26), Vector2(0.807403, -0.59)]
const AIM_B := [Vector2(0.947418, 0.32), Vector2(0.953939, -0.30), Vector2(0.784602, -0.62)]
const TIP_A := [Vector2(85.63, 8.11), Vector2(118.8, -59.11), Vector2(106.41, -104.92)]
const TIP_B := [Vector2(107.55, 10.66), Vector2(108.91, -58.58), Vector2(91.71, -97.93)]
const CONTACT := [Vector2(-48, -76), Vector2(-52, -60), Vector2(-48, -46)]
const BAR_CONTACT := Vector2(-46, -48)
const BAR_FALLEN := Vector2(-98, -66)

var actor: Actor
var data: Dictionary
var hp: int
var strike: float
var impact: Vector2
var guard: Vector2
# Правый край шкалы относительно стоп. При замахе оставляем место плащу.
var bar_end: Vector2
var _home: Vector2
var _lunge: Vector2
var _aim: Vector2
var _facing: Vector2
var _fallen: Vector2
var _receiving: bool


func prepare(model: Actor, hero: Dictionary, lane: int, enemy: Vector2,
		contact_time: float, receiving: bool) -> void:
	actor = model
	data = hero
	strike = contact_time
	_receiving = receiving
	var front: bool = int(data.slot) < 2
	_home = Vector2(510 if front else 362, 432 + (lane - 1) * 84)
	guard = _home + Vector2(34 if front else 92, 0) if receiving else _home
	_facing = _home.direction_to(enemy)
	_fallen = _facing
	impact = enemy + CONTACT[lane]
	if data.role == "a":
		# При падении разворачиваем клинок вдоль свободной стороны поля,
		# иначе его конец заходит на вторую фигуру или нижнюю панель.
		if lane != 1:
			_fallen = Vector2(0.436, 0.9 if lane == 0 else -0.9)
		_aim = AIM_A[lane]
		_lunge = impact - TIP_A[lane]
	else:
		_aim = AIM_B[lane]
		_lunge = impact - TIP_B[lane]


func present(t: float, waiting: bool) -> void:
	hp = int(data.hp)
	bar_end = Vector2(-64 if data.role == "a" else -74, -66)
	if waiting:
		actor.position = _home
		actor.pose("idle", t, _facing)
		return

	# Снимок уже содержит итог обмена. До события убираем только его вклад.
	if t < RESTORE:
		hp -= int(data.heal)
	if _receiving and t < REPLY:
		hp += int(data.hit)
	if hp <= 0 and not _receiving:
		bar_end = BAR_FALLEN
		actor.position = _home
		actor.pose("fall", 1.0, _fallen)
		return

	var approach := maxf(0.0, strike - 0.27)
	var recover := strike + 0.24
	if _receiving and t >= REPLY:
		var age := maxf(0.0, inverse_lerp(REPLY + HOLD, 1.0, t))
		actor.position = guard.lerp(_home, smoothstep(0.0, 0.86, age))
		if hp <= 0:
			bar_end = bar_end.lerp(BAR_FALLEN, smoothstep(0.0, 0.55, age))
			actor.pose("fall", age, _facing.lerp(_fallen, smoothstep(0.06, 0.72, age)))
		else:
			bar_end.x -= 24.0 * sin(PI * sqrt(age))
			actor.pose("hit", age, _facing)
	elif t < approach or strike > 1.0:
		actor.position = _home.lerp(guard, smoothstep(0.18, 0.64, t))
		actor.pose("idle", t if strike > 1.0 else t * (approach - t), _facing)
	elif t < strike:
		var windup := inverse_lerp(approach, strike, t)
		var drive := smoothstep(0.08, 0.94, windup)
		var step_back := 8.0 * sin(PI * smoothstep(0.0, 0.38, windup))
		bar_end.x -= 8.0 * smoothstep(0.0, 0.48, windup)
		bar_end = bar_end.lerp(BAR_CONTACT, smoothstep(0.72, 1.0, windup))
		actor.position = _home.lerp(_lunge, drive) - Vector2.RIGHT * step_back
		actor.pose("windup", windup, _facing.lerp(_aim, drive))
	elif t < recover:
		var follow := maxf(0.0, inverse_lerp(strike + HOLD, recover, t))
		var retreat := smoothstep(0.0, 1.0, follow)
		bar_end = BAR_CONTACT.lerp(bar_end, smoothstep(0.1, 0.8, follow))
		actor.position = _lunge.lerp(guard, retreat)
		actor.pose("strike", follow, _aim.lerp(_facing, retreat))
	else:
		actor.position = guard
		var end := REPLY if _receiving else 1.0
		actor.pose("idle", (t - recover) * (end - t), _facing)
