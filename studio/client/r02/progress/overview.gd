extends Control

# Личный лист использует готовые итоги из того же снимка, что и выбор героя.
const Portrait := preload("res://r02/progress/portrait.gd")
const Interface := preload("res://r02/insignia/interface.gd")
const GOLD := Color("efc782")
const MINT := Color("95e6bd")
const RULE := Color("527476")
var _portrait := Portrait.new(true, false, true)
var _picker: OptionButton
var _targets: Button
var _milestones: Button
var _window: Window
var _saved: Vector2i
var _zoom := 1.0
var _compact := false
var _split := 0.0
var _left := 0.0
var _top := 0.0


func mount(picker: OptionButton, targets: Button, milestones: Button) -> void:
	_picker = picker
	_targets = targets
	_milestones = milestones
	add_child(_portrait)
	Interface.apply(self)
	for button in [%Back, %Option0, %Option1, %Skills, targets, milestones, %Cancel, %Apply]:
		Interface.button(button, "primary" if button == %Apply else "secondary")
	for label in [%Title, %HeroName, %Attack, %Health, %Section, %Effect0, %Effect1, %Current, %Next, %Forecast, %GuildName]:
		Interface.label(label, "title")
	for label in [%Title, %HeroLevel, %Section, %GuildLevel, %OpenTitle]:
		label.add_theme_color_override("font_color", GOLD)
	for label in [%Before, %After, %Weapon, %Help, %Inactive]:
		label.add_theme_color_override("font_color", Interface.MUTED)
	%Next.add_theme_color_override("font_color", MINT)
	%Forecast.add_theme_color_override("font_color", GOLD)
	for row in [%Option0, %Option1]:
		row.focus_entered.connect(_inspect.bind(row))
		row.mouse_entered.connect(_inspect.bind(row))
		row.mouse_exited.connect(_restore_preview)
	get_parent().resized.connect(_arrange)
	visibility_changed.connect(_canvas)
	tree_exiting.connect(_detach)
	_canvas()


func present(view: Dictionary, account: Dictionary) -> void:
	var id: String = view.get("hero_id", "")
	_portrait.present(account, id)
	var hero := {}
	if not id.is_empty() and id == account.get("hero_id"):
		for member in account.get("heroes", []):
			if member.get("id") == id:
				hero = member
				break
	if not hero.is_empty():
		%HeroName.text = Portrait.display_name(hero, account.heroes)
		%HeroName.tooltip_text = %HeroName.text
	var role: Dictionary = hero.role if hero.get("role") is Dictionary else {}
	%Role.text = role.get("title", "")
	%Weapon.text = hero.get("weapon", "")
	%Attack.text = "Атака   %s" % hero.attack if hero.has("attack") else ""
	%Health.text = "Здоровье   %s" % hero.health if hero.has("health") else ""
	var remaining: Variant = hero.get("xp_to_next")
	%Remaining.text = "До следующего уровня · %d" % remaining if remaining != null else ""
	for label in [%Role, %Weapon, %Attack, %Health, %Remaining]:
		label.tooltip_text = label.text
		label.mouse_filter = MOUSE_FILTER_PASS
	_arrange()


func comparison(selected: int, replacing: bool) -> void:
	%After.text = "Вместо прежнего бонуса" if replacing else "После применения"
	%Next.visible = selected >= 0
	%After.visible = %Next.visible
	%Forecast.visible = false
	%Forecast.text = ""
	_restore_preview()
	for i in 2:
		var state: Label = [%State0, %State1][i]
		state.add_theme_color_override("font_color", MINT if i == selected else Interface.MUTED)
	queue_redraw()


# Наведение и фокус показывают доступный эффект, но не подменяют черновик.
func _inspect(row: Button) -> void:
	if %Next.visible or not row.visible or row.disabled:
		return
	%After.text = "Доступно на выбор"
	%After.show()
	%Forecast.text = %Effect0.text if row == %Option0 else %Effect1.text
	%Forecast.show()


func _restore_preview() -> void:
	for row in [%Option0, %Option1]:
		if row.has_focus() and not row.disabled:
			_inspect(row)
			return
	for row in [%Option0, %Option1]:
		if row.visible and not row.disabled:
			_inspect(row)
			return


func _detach() -> void:
	get_parent().resized.disconnect(_arrange)
	_release()


func _release() -> void:
	if not is_instance_valid(_window):
		return
	var previous := _window
	_window = null
	previous.size_changed.disconnect(_canvas)
	previous.content_scale_size = _saved


func _canvas() -> void:
	if not is_visible_in_tree():
		_release()
		return
	if get_viewport() == get_window():
		if _window == null:
			_window = get_window()
			_saved = _window.content_scale_size
			_window.size_changed.connect(_canvas)
		var physical := _window.size
		if physical.y > 0:
			var width := clampi(roundi(720.0 * physical.x / physical.y), 740, 1280)
			if _window.content_scale_size != Vector2i(width, 720):
				_window.content_scale_size = Vector2i(width, 720)
	_arrange()


func _place(node: Control, x: float, y: float, w: float, h: float, font := 0) -> void:
	if font > 0:
		var px := roundi(font * _zoom)
		if node is Label and node.autowrap_mode == TextServer.AUTOWRAP_OFF:
			var face := node.get_theme_font("font")
			while px > font and face.get_multiline_string_size(node.text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x > w:
				px -= 1
		node.add_theme_font_size_override("font_size", px)
	node.position = Vector2(x, y)
	node.size = Vector2(w, h)


func _arrange() -> void:
	if not is_visible_in_tree() or not _picker:
		return
	var area: Vector2 = get_parent().size
	if area.x <= 0 or area.y <= 0:
		return
	# В узком окне портрет и выбор героя уходят в строку над сравнением.
	var w := clampf(roundf(720.0 * area.x / area.y), 740, 1280)
	_compact = w < 1110
	size = Vector2(w, 720)
	scale = Vector2.ONE * minf(area.x / w, area.y / 720)
	position = (area - size * scale.x) * 0.5
	_zoom = clampf(1.0 / scale.x, 1.0, 1.25)
	_left = 24 if _compact else 354
	_top = 233 if _compact else 106
	_split = floorf((_left + w - 24) / 2)
	var col := _split - _left - 18
	var right := _split + 18
	_place(%Back, 24, 18, 116, 48, 16)
	_place(%Title, 158, 16, 162, 50, 25)
	var x := 326.0
	for link in [%Skills, _targets, _milestones]:
		if link.visible:
			var width := 146 if link == _targets else 108
			_place(link, x, 18, width, 48, 16)
			x += width + 10
	if _compact:
		_place(_picker, _split + 18, 93, col, 46, 16)
		_portrait.position = Vector2(24, 91)
		_portrait.scale = Vector2.ONE * 0.4
		_place(%HeroName, 172, 92, _split - 182, 38, 21)
		_place(%HeroLevel, 172, 132, _split - 182, 32, 16)
		_place(%Role, 172, 166, _split - 182, 34, 16)
		_place(%Weapon, right, 141, col, 29, 16)
		_place(%Experience, right, 170, col, 26, 16)
		_place(%Remaining, right, 196, col, 27, 15)
	else:
		_place(_picker, w - 386, 18, 362, 48, 17)
		_portrait.position = Vector2(24, 102)
		_portrait.scale = Vector2.ONE * 0.88
		_place(%HeroName, 26, 369, 296, 45, 28)
		_place(%HeroLevel, 26, 416, 296, 31, 18)
		_place(%Role, 26, 451, 296, 32, 18)
		_place(%Weapon, 26, 486, 296, 30, 17)
		_place(%Experience, 26, 532, 296, 30, 17)
		_place(%Remaining, 26, 563, 296, 30, 17)
	_place(%Attack, _left + 52, _top, col - 52, 44, 21)
	_place(%Health, _left + 52, _top + 51, col - 52, 44, 21)
	var gap := 10 if _compact else 22
	var row := 67 if _compact else 90
	_place(%Section, _left, _top + 97 + gap, col, 40, 21)
	for i in 2:
		var y := _top + 137 + gap * 2 + i * (row + gap)
		_place([%Option0, %Option1][i], _left, y, col, row)
		_place([%Effect0, %Effect1][i], 14, 0, col - 157, row, 18)
		_place([%State0, %State1][i], col - 140, 0, 126, row, 15)
	_place(%Inactive, _left, _top + 148 + gap, col, 48, 18)
	_place(%Before, right, _top, col, 29, 17)
	_place(%Current, right, _top + 30, col, 47, 26)
	_place(%Preview, right, _top + 83 + gap, col, 82)
	_place(%After, 0, 0, col, 32, 16)
	_place(%Next, 0, 32, col, 49, 28)
	_place(%Forecast, 0, 32, col, 49, 28)
	_place(%Hint, right, _top + 170 + gap, col, 84 if _compact else 124, 17)
	var half := floorf((col - 14) / 2)
	_place(%Cancel, right, 534, half, 54, 17)
	_place(%Apply, right + half + 14, 534, half, 54, 19)
	_place(%Message, _left, 544, col, 58, 15)
	_place(%GuildName, 24, 624, _split - 158, 36, 20)
	_place(%GuildLevel, 24, 665, _split - 148, 34, 16)
	_place(%Fame, _split - 124, 625, 112, 33, 15)
	if %Unlocks.text.is_empty():
		_place(%OpenTitle, right, 625, col, 72, 16)
	else:
		_place(%OpenTitle, right, 625, 100, 34, 16)
		_place(%Unlocks, right + 103, 625, col - 103, 86, 15)
		%Unlocks.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	_place(%Help, w - 390, 18, 366, 45, 15)
	%Help.visible = not _picker.visible and x < w - 390
	queue_redraw()


func _draw() -> void:
	if _picker == null:
		return
	var w := size.x
	draw_rect(Rect2(Vector2.ZERO, size), Color("091922"))
	draw_polygon(PackedVector2Array([Vector2(0, 0), Vector2(w, 0), size, Vector2(0, 720)]),
		PackedColorArray([Color("234448"), Color("10252f"), Color("091922"), Color("112932")]))
	for y in [80, 612]:
		draw_line(Vector2(24, y), Vector2(w - 24, y), Color(GOLD, 0.6))
	if not _compact:
		draw_line(Vector2(338, 106), Vector2(338, 588), RULE)
	draw_line(Vector2(_split, _top), Vector2(_split, 588), RULE)
	for i in 2:
		var label: Label = [%Attack, %Health][i]
		if label.text.is_empty():
			continue
		var p := label.position + Vector2(-30, 22)
		var tone := GOLD if i == 0 else MINT
		draw_circle(p, 20, Color(tone, 0.08))
		draw_arc(p, 20, 0, TAU, 48, Color(tone, 0.7), 1.5, true)
		if i == 0:
			draw_line(p + Vector2(-10, 10), p + Vector2(9, -9), tone, 3, true)
			draw_line(p + Vector2(-10, 1), p + Vector2(-1, 10), tone, 3, true)
			draw_polygon(PackedVector2Array([p + Vector2(2, -8), p + Vector2(11, -11), p + Vector2(8, -2)]), PackedColorArray([tone]))
		else:
			draw_circle(p + Vector2(-5, -4), 6, tone)
			draw_circle(p + Vector2(5, -4), 6, tone)
			draw_polygon(PackedVector2Array([p + Vector2(-10, -1), p + Vector2(10, -1), p + Vector2(0, 11)]), PackedColorArray([tone]))
