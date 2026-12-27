extends Control

const Marks := preload("res://r02/insignia/marks.gd")
const Crest := preload("res://r02/insignia/company.gd")
const SLOTS := ["Перед 1", "Перед 2", "Тыл 1", "Тыл 2", "Тыл 3"]
const FADED := Color("#9ba9ad")
const PAPER := Color("#f4ead6")

var _heroes: Array = []
var _colors := {}
var _warned := {}
var _finished := false


func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)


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
	queue_redraw()


func _time(ticks: int) -> String:
	if ticks <= 0:
		return "готов"
	return ("%.1f с" % (ceilf(ticks / 6.0) / 10.0)).replace(".", ",")


func _draw() -> void:
	var font := get_theme_default_font()
	for i in _heroes.size():
		var hero: Dictionary = _heroes[i]
		var style: int = _colors[hero.hero_id]
		var hp := int(hero.hp)
		var total := maxi(1, int(hero.max_hp))
		var ink := PAPER if hp > 0 else FADED
		var tint := Crest.TONES[style] if hp > 0 else FADED
		var y := 15.0 + 24.0 * i
		if _warned.has(int(hero.actor_id)):
			var key := "front_risk" if int(hero.slot) < 2 else "back_risk"
			var mark := Marks.texture("heavy_risk" if _warned[int(hero.actor_id)] == "heavy" else key)
			draw_texture_rect(mark, Rect2(2, y - 8, 16, 16), false)
			draw_rect(Rect2(44, y - 10, 81, 20), Color("#f3a185"), false, 1)
		Crest.stamp(self, Vector2(30, y), style, 10)
		draw_string(font, Vector2(48, y + 5), SLOTS[int(hero.slot)], HORIZONTAL_ALIGNMENT_LEFT, 78, 15, tint)
		draw_rect(Rect2(130, y - 9, 124, 19), Color("#0a1116"))
		draw_rect(Rect2(130, y - 9, 124.0 * hp / total, 19), Color("#255c53"))
		draw_string(font, Vector2(130, y + 5), "%d / %d" % [hp, total], HORIZONTAL_ALIGNMENT_CENTER, 124, 15, ink)
		var focus := "Цель %d" % int(hero.selected) if hp > 0 else "Выбыл"
		draw_string(font, Vector2(264, y + 5), focus, HORIZONTAL_ALIGNMENT_LEFT, 106, 15, ink)
		var at := Vector2(size.x - 290, size.y - 76 + i * 27)
		Crest.stamp(self, at, style, 10)
		var action := "Выбыл"
		if hp > 0:
			action = "Мощный · " + _time(int(hero.cooldown_ticks))
			if int(hero.brace_remaining) > 0:
				action = "Прикрытие · ударов %d" % int(hero.brace_remaining)
			elif hero.build.get("secondary") in ["sweep", "brace_hit", "mend"]:
				var skill: String = {"sweep":"Размах", "brace_hit":"Защита", "mend":"Лечение"}[hero.build.secondary]
				action = "Мощный %s   %s %s" % [_time(int(hero.cooldown_ticks)), skill, _time(int(hero.secondary_ticks))]
			if _finished:
				action = "Зал завершён"
		draw_string(font, at + Vector2(18, 5), action, HORIZONTAL_ALIGNMENT_LEFT, 254, 15, tint)
