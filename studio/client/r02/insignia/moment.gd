extends Control

const Company := preload("res://r02/insignia/company.gd")
const Marks := preload("res://r02/insignia/marks.gd")
const Intent := preload("res://r02/field/intent.gd")
const ICE := Color("#97e2f2")
const FIRE := Color("#ffb157")
var _hit: Dictionary = {}
var _emblem := -1


func _init() -> void:
	custom_minimum_size = Vector2(112, 32)
	size_flags_horizontal = SIZE_SHRINK_CENTER
	size_flags_vertical = SIZE_SHRINK_CENTER
	mouse_filter = MOUSE_FILTER_IGNORE
	hide()


# Use the party in the receipt, even if the current formation has changed.
func present(attempt: Dictionary, hero_id: String) -> bool:
	_hit = {}
	_emblem = -1
	hide()
	if hero_id.is_empty() or not attempt.get("battle") is Dictionary:
		return false
	var battle: Dictionary = attempt.battle
	var hit: Variant = battle.get("moment")
	var steps := int(attempt.get("steps", 0))
	if not hit is Dictionary or hit.get("hero_id") != hero_id:
		return false
	var tick := int(hit.get("tick", -1))
	if tick < 16 or tick >= steps or tick >= int(battle.get("ticks", steps)) or not _confirmed(hit):
		return false
	var ids: Array[String] = []
	for member in attempt.get("members", []):
		ids.append(member.hero_id)
	if not ids.has(hero_id):
		return false
	_emblem = Company.palette(ids)[hero_id]
	_hit = hit.duplicate()
	show()
	queue_redraw()
	return true


static func _confirmed(hit: Dictionary) -> bool:
	if int(hit.get("action_id", 0)) <= 0:
		return false
	for field in ["actor_id", "victim_id", "damage", "blocked", "hp", "shield_loss", "shield"]:
		if int(hit.get(field, -1)) < 0:
			return false
	if hit.damage > 0 and hit.shield > 0:
		return false
	var attack: String = hit.get("attack", "")
	if attack == "counter":
		return (int(hit.victim_id) in [0, 101, 102] and int(hit.actor_id) in range(1, 6)
			and (hit.get("threat") == null or Intent.COLORS.has(hit.threat))
			and hit.shield_loss == 0 and hit.shield == 0
			and (hit.damage > 0 or (hit.hp > 0 and hit.blocked > 0)))
	return (int(hit.actor_id) in [0, 101, 102] and int(hit.victim_id) in range(1, 6)
		and attack in ["basic", "power_strike", "sweep", "brace_hit", "cover", "sunder"]
		and hit.get("threat") == null and hit.blocked == 0
		and (hit.damage > 0 or (hit.hp > 0 and hit.shield_loss > 0)))


func _draw() -> void:
	if _hit.is_empty():
		return
	var incoming: bool = _hit.attack == "counter"
	var source := Vector2(13, 16)
	var target := Vector2(74, 16)
	draw_rect(Rect2(0, 2, 112, 28), Company.INK)
	Company.stamp(self, target if incoming else source, _emblem, 11)
	var enemy := source if incoming else target
	var number := int(_hit.actor_id if incoming else _hit.victim_id)
	draw_rect(Rect2(enemy - Vector2(9, 10), Vector2(18, 20)), FIRE, false, 1.5)
	draw_string(get_theme_default_font(), enemy + Vector2(-9, 5), str(number),
			HORIZONTAL_ALIGNMENT_CENTER, 18, 14, FIRE)
	if not incoming:
		draw_texture_rect(Marks.texture(_hit.attack), Rect2(28, 5, 22, 22), false)
	elif _hit.get("threat") != null:
		draw_set_transform(Vector2(39, 16), 0, Vector2(-1, 1))
		Intent.draw_threat(self, _hit.threat, Intent.COLORS[_hit.threat])
		draw_set_transform(Vector2.ZERO)
	var start := 26 if incoming and _hit.get("threat") == null else 51
	draw_line(Vector2(start, 16), Vector2(60, 16), Color.WHITE, 2)
	draw_polyline(PackedVector2Array([Vector2(55, 11), Vector2(60, 16),
			Vector2(55, 21)]), Color.WHITE, 2, true)
	_outcome(Vector2(99, 16))


func _outcome(at: Vector2) -> void:
	if _hit.blocked > 0:
		# A closed ring is reserved for a fully stopped hit.
		draw_arc(at, 9, 0, TAU if _hit.damage == 0 else PI, 24, ICE, 3, true)
	if _hit.shield_loss > 0:
		var gap := 4 if _hit.shield == 0 else 0
		for side in [-1, 1]:
			draw_polyline(PackedVector2Array([at + Vector2(side * gap, -7),
					at + Vector2(side * 8, -7), at + Vector2(side * 7, 3),
					at + Vector2(side * gap, 9)]), ICE, 2.5, true)
	if _hit.damage > 0:
		draw_line(at + Vector2(-5, 6), at + Vector2(5, -6), FIRE, 4, true)
		if _hit.hp == 0:
			draw_line(at + Vector2(-5, -6), at + Vector2(5, 6), FIRE, 4, true)
