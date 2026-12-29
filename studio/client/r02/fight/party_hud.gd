extends Control

signal inspect_requested(actor: int)

const Role := preload("res://r02/insignia/role.gd")
const SkillStrip := preload("res://r02/fight/skill_strip.gd")
const Impacts := preload("res://r02/field/impacts.gd")
const PartyIntent := preload("res://r02/insignia/party_intent.gd")
const Contact := preload("res://r02/field/contact.gd")
const SKILLS := {"sweep":"Размах", "brace_hit":"Защита", "cover":"Прикрытие",
	"sunder":"Пробой", "mend":"Лечение"}
const Marks := preload("res://r02/insignia/marks.gd")
const Crest := preload("res://r02/insignia/company.gd")
const SLOTS := ["Перед 1", "Перед 2", "Тыл 1", "Тыл 2", "Тыл 3"]
const FADED := Color("#9ba9ad")
const PAPER := Color("#f4ead6")

var _badges: Array[Role] = []
var _strips: Array[SkillStrip] = []
var _heroes: Array = []
var _standalone := false
var _colors := {}
var _warned := {}
var _pairs := {}
var _aims := {}
var _landed := {}
var _finished := false


func _ready() -> void:
	mouse_filter = MOUSE_FILTER_STOP
	mouse_default_cursor_shape = CURSOR_POINTING_HAND
	tooltip_text = "Пауза отряда и обзор героя · Повторный щелчок — весь отряд"
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	for i in 3:
		var badge := Role.new()
		add_child(badge)
		_badges.append(badge)
	for i in 3:
		var strip := SkillStrip.new()
		add_child(strip)
		_strips.append(strip)


func _row_at(point: Vector2) -> int:
	if _finished or _heroes.size() < 2 or point.x < 0 or point.x >= 592:
		return -1
	for i in _heroes.size():
		if absf(point.y - row_center(i)) < 12.5 and _heroes[i].hp > 0:
			return i
	return -1


func _has_point(point: Vector2) -> bool:
	return _row_at(point) >= 0


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var index := _row_at(event.position)
		if index >= 0:
			accept_event()
			inspect_requested.emit(int(_heroes[index].actor_id))


func set_ready_effect(enabled: bool) -> void:
	for strip in _strips:
		strip.set_ready_effect(enabled)


static func uses_rows(view: Dictionary) -> bool:
	return view.has("heroes") or SkillStrip.has_belt(view)


func skill_text(actor: int) -> String:
	for i in _heroes.size():
		if int(_heroes[i].actor_id) == actor and _strips[i].visible:
			return _strips[i].accessibility_description
	return ""


func present(view: Dictionary, contacts: Node2D) -> void:
	_pairs.clear()
	_heroes = view.get("heroes", [])
	_standalone = _heroes.is_empty() and SkillStrip.has_belt(view)
	if _standalone:
		# В одиночном снимке нет строя. Шкала и пять мест лежат на верхнем уровне.
		# В общем снимке номер числовой, а у участника и его роли — строковый.
		var build: Dictionary = view.build.duplicate()
		if not build.hero_id is String:
			build.hero_id = str(int(build.hero_id))
		_heroes = [{
			"actor_id": 0, "hero_id": build.hero_id, "build": build,
			"hp": view.hero_hp, "max_hp": view.hero_max, "slot_ticks": view.get("slot_ticks"),
			"brace_remaining": view.get("brace_remaining", 0),
		}]
	visible = not _heroes.is_empty()
	if not visible:
		for strip in _strips:
			strip.hide()
		return
	_finished = view.finished
	_warned.clear()
	if not _standalone:
		_pairs = Impacts.pressure_pairs(view, contacts)
	# Те же контакты, что и у клинка. Пока след на поле, выбор следующей
	# цели в расчёте ещё не является новым замахом.
	_aims.clear()
	_landed.clear()
	for hit: Contact in contacts.get_children():
		if hit.restored > 0 or hit.victim_id not in range(1, 6):
			continue
		if not _aims.has(hit.actor_id):
			_aims[hit.actor_id] = []
		_aims[hit.actor_id].append(hit.victim_id)
		if hit.hp_loss > 0 or hit.shield_loss > 0:
			_landed[hit.actor_id] = true
	for intent in view.get("windups", []):
		if intent.get("attack") not in ["counter", "mend"] and intent.has("actor_id"):
			_landed.erase(int(intent.actor_id))
			_aims[int(intent.actor_id)] = intent.get("victim_ids", [])
		if intent.get("attack") == "counter" and intent.has("threat") and intent.has("victim_id"):
			_warned[int(intent.victim_id)] = intent.threat
	for event in view.get("events", []):
		if event.kind == "contact" and event.get("attack") == "counter" and event.has("threat") and event.has("victim_id"):
			_warned[int(event.victim_id)] = event.threat
	var ids := []
	for hero in _heroes:
		ids.append(hero.hero_id)
	if ids.size() != _colors.size() or not _colors.has_all(ids):
		_colors = Crest.palette(ids)
	for i in _badges.size():
		var strip := _strips[i]
		if i < _heroes.size():
			var solo := _heroes.size() == 1
			strip.position = Vector2(88, 42) if solo else Vector2(358, row_center(i) - 11.5)
			strip.size = Vector2(304, 26) if solo else Vector2(222, 23)
			strip.present(_heroes[i], _finished, not solo)
		else:
			strip.hide()
		var badge := _badges[i]
		var id := Role.from_build(_heroes[i]) if i < _heroes.size() else ""
		if badge.get_meta("role", "") != id:
			badge.set_meta("role", id)
			badge.present(id)
		var side := 34.0 if _heroes.size() == 1 else 24.0
		badge.size = Vector2.ONE * side
		badge.position = Vector2(48, row_center(i) - side * 0.5)
	queue_redraw()


# Счётчики относятся к текущему залу. Не складываем попадания по
# разным целям и не приписываем полученный блок автору защиты.
static func _positive(value: Variant) -> bool:
	return typeof(value) in [TYPE_INT, TYPE_FLOAT] and value > 0 and value == int(value)


static func contribution(hero: Dictionary) -> String:
	var facts := PackedStringArray()
	var healing: Variant = hero.get("healing")
	if healing is Dictionary and _positive(healing.get("given")):
		facts.append("Вылечено %d ОЗ" % int(healing.given))
	var uses: Variant = hero.get("useful_actions")
	if uses is Dictionary:
		for key in ["cover", "sweep", "sunder", "brace_hit"]:
			if _positive(uses.get(key)):
				facts.append("%s ×%d" % [SKILLS[key], int(uses[key])])
				break
	if _positive(hero.get("interrupted")):
		facts.append("Сорвано атак %d" % int(hero.interrupted))
	if _positive(hero.get("blocked")):
		facts.append("Блок %d" % int(hero.blocked))
	if uses is Dictionary and _positive(uses.get("power_strike")):
		facts.append("Мощный удар ×%d" % int(uses.power_strike))
	return "   ·   ".join(facts.slice(0, 2))


func _recipient(actor: int) -> String:
	for row: Dictionary in _heroes:
		if row.actor_id == actor:
			return "№" + str(row.hero_id)
	return ""


func _healing_line(first: Contact, contacts: Node2D) -> String:
	var recipients := PackedStringArray()
	for hit: Contact in contacts.get_children():
		if (not hit.visible or hit.restored <= 0 or hit.actor_id != first.actor_id
				or hit.action_id != first.action_id or hit.tick != first.tick
				or hit.victim_id not in [first.victim_id, first.second_patient]):
			continue
		var label := _recipient(hit.victim_id)
		if not label.is_empty():
			recipients.append("%s +%d ОЗ" % [label, hit.restored])
	if recipients.is_empty():
		return "Лечение"
	return "Лечение · " + " · ".join(recipients)


func paused_line(hero: Dictionary, contacts: Node2D, windups: Array) -> String:
	var actor := int(hero.actor_id)
	if _finished or hero.hp <= 0:
		return _readiness(hero)
	# У ответного удара свой action_id. Источник блока задаёт исходное
	# прикрытие, даже когда его последний заряд уже исчез со снимка.
	var latest := -1
	var protected_hero := ""
	for hit: Contact in contacts.get_children():
		if (not hit.visible or hit.tick <= latest or hit._move != "counter"
				or hit.school == null or hit.school._cover <= 0
				or hit.school._source != actor or hit.school._action <= 0):
			continue
		var recipient := _recipient(hit.victim_id)
		if not recipient.is_empty():
			latest = hit.tick
			protected_hero = recipient
	if not protected_hero.is_empty():
		return "Прикрытие · блок для " + protected_hero
	for intent: Dictionary in windups:
		if intent.get("actor_id") == actor and intent.get("kind") == "started" and intent.get("attack") is String:
			var skill: String = SKILLS.get(intent.attack, "Мощный удар" if intent.attack == "power_strike" else "Удар")
			return "Подготовка · " + skill
	# След принадлежит полю и очищается вместе с залом. Идентификаторы
	# получателей взяты из cover_ids именно этого действия.
	for hit: Contact in contacts.get_children():
		if hit.actor_id != actor or hit.action_id <= 0 or not hit.visible:
			continue
		if hit._move == "cover" and hit.school != null and hit.school._source == actor and hit.school._action == hit.action_id:
			var recipients := PackedStringArray()
			for id: int in hit.school._ids:
				var label := _recipient(id)
				if label.is_empty():
					return "Прикрытие"
				recipients.append(label)
			if not recipients.is_empty():
				return "Прикрытие для " + ", ".join(recipients)
		if hit.restored > 0:
			return _healing_line(hit, contacts)
		if hit.hp_loss > 0 or hit.shield_loss > 0:
			return "Удар по группе" if hit.fan else "Попал по цели №%d" % hit.victim_id
	var facts := contribution(hero)
	return "За зал · " + facts if not facts.is_empty() else _readiness(hero)


func row_center(index: int) -> float:
	return 39.0 + (index - (_heroes.size() - 1) * 0.5) * 25.0


func _time(ticks: int) -> String:
	if ticks <= 0:
		return "готов"
	return ("%.1f с" % (ceilf(ticks / 6.0) / 10.0)).replace(".", ",")


func _readiness(hero: Dictionary) -> String:
	if _finished:
		return "Зал завершён"
	if int(hero.hp) <= 0:
		return "Выбыл"
	if SkillStrip.has_belt(hero):
		return SkillStrip.summary(hero)
	var text := "Мощный " + _time(int(hero.cooldown_ticks))
	if int(hero.brace_remaining) > 0:
		text += "   Блок ×%d" % int(hero.brace_remaining)
	elif not Role.from_build(hero).is_empty() and SKILLS.has(hero.build.secondary):
		text += "   %s %s" % [SKILLS[hero.build.secondary], _time(int(hero.secondary_ticks))]
	return text


func changed_target(id: int) -> bool:
	# Нижний прицел принадлежит первому участнику. Он может уже
	# переключиться, пока верхняя строка ещё показывает адресата удара.
	return (not _finished and _heroes.size() == 1 and _landed.has(0)
			and id not in _aims.get(0, []) and int(_heroes[0].hp) > 0)


func _target(hero: Dictionary) -> String:
	if int(hero.hp) <= 0 or _finished:
		return ""
	var ids: Array = _aims.get(int(hero.actor_id), [])
	if ids.size() > 2:
		return "Группа"
	if ids.size() == 2:
		return "%d+%d" % [int(ids[0]), int(ids[1])]
	return str(int(ids[0])) if ids.size() == 1 else ""


func _draw() -> void:
	var font := get_theme_default_font()
	var solo := _heroes.size() == 1
	for i in _heroes.size():
		var hero: Dictionary = _heroes[i]
		var style: int = _colors[hero.hero_id]
		var hp := int(hero.hp)
		var total := maxi(1, int(hero.max_hp))
		var ink := PAPER if hp > 0 else FADED
		var tint := Crest.TONES[style] if hp > 0 else FADED
		var y := row_center(i)
		var actor := int(hero.actor_id)
		if not _standalone and (_pairs.has(actor) or _warned.has(actor)):
			if _pairs.has(actor):
				PartyIntent.draw_mark(self, Vector2(9, y), "pair", 1.0 if _pairs[actor] else 0.0)
			else:
				var key := "front_risk" if int(hero.slot) < 2 else "back_risk"
				var mark := Marks.texture("heavy_risk" if _warned[actor] == "heavy" else key)
				draw_texture_rect(mark, Rect2(1, y - 8, 16, 16), false)
			draw_rect(Rect2(18, y - 12, 29, 24), Color("#f3a185"), false, 1)
		Crest.portrait(self, Vector2(32, y), style, 11)
		var title := "№%s %s" % [hero.hero_id, Role.ROLES.get(Role.from_build(hero), "")]
		var belt := _strips[i].visible
		var state := ""
		if belt:
			if _finished or hp <= 0:
				state = _readiness(hero)
			elif int(hero.brace_remaining) > 0:
				state = "Блок ×%d" % int(hero.brace_remaining)
			if not solo and not state.is_empty():
				title = "№%s %s" % [hero.hero_id, "Итог" if _finished else state]
		var target := _target(hero)
		var line := y - 14 if solo else y
		var left := 88 if solo else 74
		var bar := 250 if solo else 204
		var width := 138 if solo else 82
		draw_string(font, Vector2(left, line + 5), title, HORIZONTAL_ALIGNMENT_LEFT, bar - left - 4, 18 if solo else 15, tint)
		draw_rect(Rect2(bar, line - 10, width, 20), Color("#080f13"))
		draw_rect(Rect2(bar, line - 10, width * clampf(float(hp) / total, 0, 1), 20), Color("#22594f"))
		draw_string(font, Vector2(bar, line + 5), "%d / %d" % [hp, total], HORIZONTAL_ALIGNMENT_CENTER, width, 15, ink)
		var seat: String = "" if _standalone else SLOTS[int(hero.slot)]
		if solo:
			var caption := ""
			if target == "Группа":
				caption = "Удар по группе"
			elif not target.is_empty():
				caption = ("Попал по №" if _landed.has(int(hero.actor_id)) else "Цель №") + target
			draw_string(font, Vector2(402, line + 5), caption, HORIZONTAL_ALIGNMENT_LEFT, 160, 16, ink)
			if not state.is_empty():
				seat = state if seat.is_empty() or _finished else seat + " · " + state
			draw_string(font, Vector2(402, y + 20), seat, HORIZONTAL_ALIGNMENT_LEFT, 160, 16, FADED)
			if not belt:
				draw_string(font, Vector2(left, y + 20), _readiness(hero), HORIZONTAL_ALIGNMENT_LEFT, 306, 17, ink)
		else:
			var place: String = seat.left(1) + seat.right(1)
			if not target.is_empty():
				place += " → " + target
			draw_string(font, Vector2(292, y + 5), place, HORIZONTAL_ALIGNMENT_LEFT, 66, 14, ink)
			if not belt:
				draw_string(font, Vector2(360, y + 5), _readiness(hero), HORIZONTAL_ALIGNMENT_LEFT, 225, 14, ink)
