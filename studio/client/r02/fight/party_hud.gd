extends Control

const Role := preload("res://r02/insignia/role.gd")
const CLASSES := {"sweep":"sweeper", "brace_hit":"defender", "cover":"guard",
	"sunder":"breaker", "mend":"healer"}
const SKILLS := {"sweep":"Размах", "brace_hit":"Защита", "cover":"Прикрытие",
	"sunder":"Пробой", "mend":"Лечение"}
const Marks := preload("res://r02/insignia/marks.gd")
const Crest := preload("res://r02/insignia/company.gd")
const SLOTS := ["Перед 1", "Перед 2", "Тыл 1", "Тыл 2", "Тыл 3"]
const FADED := Color("#9ba9ad")
const PAPER := Color("#f4ead6")

var _badges: Array[Role] = []
var _heroes: Array = []
var _colors := {}
var _warned := {}
var _finished := false


func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	for i in 3:
		var badge := Role.new()
		add_child(badge)
		_badges.append(badge)


func present(view: Dictionary) -> void:
	_heroes = view.get("heroes", [])
	visible = not _heroes.is_empty()
	if not visible:
		return
	_finished = view.finished
	_warned.clear()
	for intent in view.get("windups", []):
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
		var badge := _badges[i]
		var id := _class_id(_heroes[i]) if i < _heroes.size() else ""
		if badge.get_meta("role", "") != id:
			badge.set_meta("role", id)
			badge.present(id)
		var side := 34.0 if _heroes.size() == 1 else 24.0
		badge.size = Vector2.ONE * side
		badge.position = Vector2(48, row_center(i) - side * 0.5)
	queue_redraw()


# Только зафиксированный набор участника. Отсутствие поля у старого
# снимка отличается от явного пустого слота приёма.
func _class_id(hero: Dictionary) -> String:
	var build: Dictionary = hero.get("build", {})
	if build.get("hero_id") != hero.hero_id or not build.has("secondary"):
		return ""
	return "swordsman" if build.secondary == null else CLASSES.get(build.secondary, "")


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
	var text := "Мощный " + _time(int(hero.cooldown_ticks))
	if int(hero.brace_remaining) > 0:
		text += "   Блок ×%d" % int(hero.brace_remaining)
	elif not _class_id(hero).is_empty() and SKILLS.has(hero.build.secondary):
		text += "   %s %s" % [SKILLS[hero.build.secondary], _time(int(hero.secondary_ticks))]
	return text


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
		if _warned.has(int(hero.actor_id)):
			var key := "front_risk" if int(hero.slot) < 2 else "back_risk"
			var mark := Marks.texture("heavy_risk" if _warned[int(hero.actor_id)] == "heavy" else key)
			draw_texture_rect(mark, Rect2(1, y - 8, 16, 16), false)
			draw_rect(Rect2(18, y - 12, 29, 24), Color("#f3a185"), false, 1)
		Crest.stamp(self, Vector2(32, y), style, 11)
		var title := "№%s %s" % [hero.hero_id, Role.ROLES.get(_class_id(hero), "")]
		var target := "Цель %d" % int(hero.selected) if hp > 0 and not _finished else ""
		var line := y - 14 if solo else y
		var left := 88 if solo else 74
		var bar := 250 if solo else 204
		var width := 138 if solo else 82
		draw_string(font, Vector2(left, line + 5), title, HORIZONTAL_ALIGNMENT_LEFT, bar - left - 4, 18 if solo else 15, tint)
		draw_rect(Rect2(bar, line - 10, width, 20), Color("#080f13"))
		draw_rect(Rect2(bar, line - 10, width * clampf(float(hp) / total, 0, 1), 20), Color("#22594f"))
		draw_string(font, Vector2(bar, line + 5), "%d / %d" % [hp, total], HORIZONTAL_ALIGNMENT_CENTER, width, 15, ink)
		var seat: String = SLOTS[int(hero.slot)]
		if solo:
			draw_string(font, Vector2(402, line + 5), seat + "   " + target, HORIZONTAL_ALIGNMENT_LEFT, 160, 16, ink)
			draw_string(font, Vector2(left, y + 20), _readiness(hero), HORIZONTAL_ALIGNMENT_LEFT, 460, 17, ink)
		else:
			var place: String = seat.left(1) + seat.right(1)
			if not target.is_empty():
				place += " → %d" % int(hero.selected)
			draw_string(font, Vector2(292, y + 5), place, HORIZONTAL_ALIGNMENT_LEFT, 66, 14, ink)
			draw_string(font, Vector2(360, y + 5), _readiness(hero), HORIZONTAL_ALIGNMENT_LEFT, 225, 14, ink)
