extends Control

# Данные и итог выбора приходят в одном снимке. Наведение меняет только сравнение.
const UI := preload("res://studio/design/ui.gd")
const Portrait := preload("res://r02/progress/portrait.gd")
const Art := preload("res://r02/progress/personal_art.gd")
var _frame := Art.new()
var _picker: OptionButton
var _targets: Button
var _milestones: Button
var _battle: Button
var _circle: Button
var _weapon_title := UI.label("Оружие", "text", UI.MUTED)
var _role_effect := UI.paragraph("", "text", UI.MUTED)
var _zoom := 1.0
var _compact := false
var _split := 0.0
var _left := 0.0
var _top := 0.0
var _guild_box := Rect2()
var _xp_box := Rect2()
var _emblem := Vector2.ZERO


func mount(picker: OptionButton, targets: Button, milestones: Button, battle: Button, circle: Button) -> void:
	_picker = picker
	_targets = targets
	_milestones = milestones
	_battle = battle
	_circle = circle
	theme = UI.theme_for()
	add_child(_frame)
	move_child(_frame, 0)
	add_child(_weapon_title)
	add_child(_role_effect)
	_role_effect.clip_text = true
	_role_effect.mouse_filter = MOUSE_FILTER_PASS
	_role_effect.add_theme_constant_override("line_spacing", 2)
	for button in [%Back, %Option0, %Option1, %Skills, targets, milestones, %Cancel, %Apply]:
		UI.apply_button(button, "primary" if button == %Apply else "normal")
		button.mouse_default_cursor_shape = CURSOR_POINTING_HAND
		button.add_theme_font_override("font", UI.face("control"))
	for label in [%Title, %HeroName, %Attributes, %Section, %Next, %Forecast, %Current, %GuildName,
			%Inactive, %Attack, %Health, %Experience, %Treasury, %Effect0, %Effect1]:
		label.add_theme_font_override("font", UI.face("title"))
		label.add_theme_color_override("font_color", UI.TITLE)
	for label in [%HeroLevel, %Treasury, %Section, %Attributes, %Experience]:
		label.add_theme_color_override("font_color", UI.GOLD)
	for label in [%Before, %After, %Remaining, %Help, %GuildLevel, %OpenTitle]:
		label.add_theme_color_override("font_color", UI.MUTED)
	for label in [%Next, %Forecast, %After, %Hint, %Message, %Inactive]:
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	for label in [%Treasury, %Attack, %Health, %Fame, %Current, %Weapon]:
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	%Apply.accessibility_description = "Подтвердить выбранный личный бонус"
	%Cancel.accessibility_description = "Снять выбор и оставить действующий бонус"
	%Next.add_theme_color_override("font_color", UI.GOOD)
	%Forecast.add_theme_color_override("font_color", UI.GOLD)
	for link in [%Skills, _targets, _milestones]:
		UI.apply_button(link, "plain")
		link.draw.connect(_symbol.bind(link))
	UI.apply_button(_picker, "normal")
	for button in [_picker, %Back, %Cancel, %Skills, _targets, _milestones, %Option0, %Option1]:
		for mode in UI.STATES + ["focus"]:
			var skin: StyleBoxFlat = button.get_theme_stylebox(mode).duplicate()
			if button == _picker:
				skin.content_margin_left = 16
				skin.content_margin_right = 8
			button.add_theme_stylebox_override(mode, _corners(skin))
	for row in [%Option0, %Option1]:
		row.focus_entered.connect(_inspect.bind(row))
		row.mouse_entered.connect(_inspect.bind(row))
		row.mouse_exited.connect(_restore_preview)
		row.draw.connect(_option_symbol.bind(row))
	get_parent().resized.connect(_arrange)
	visibility_changed.connect(_arrange)
	_arrange()


func _corners(skin: StyleBoxFlat) -> StyleBoxFlat:
	skin.corner_radius_top_left = 15
	skin.corner_radius_bottom_right = 15
	skin.corner_radius_bottom_left = 5
	skin.corner_radius_top_right = 5
	return skin


func present(view: Dictionary, account: Dictionary) -> void:
	var id: String = view.get("hero_id", "")
	var hero := {}
	if not id.is_empty() and id == account.get("hero_id"):
		for member in account.get("heroes", []):
			if member.get("id") == id:
				hero = member
				break
	if not hero.is_empty():
		%HeroName.text = Portrait.display_name(hero, account.heroes)
		%HeroName.tooltip_text = %HeroName.text
	%Before.visible = not %Inactive.visible or not view.get("current", "").is_empty()
	%Current.visible = %Before.visible
	_frame.present(hero.get("id", ""), %HeroName.text)
	var role: Dictionary = hero.role if hero.get("role") is Dictionary else {}
	%Role.text = role.get("title", "")
	_role_effect.text = role.get("effect", "")
	_role_effect.tooltip_text = _role_effect.text
	%Weapon.text = hero.get("weapon", "")
	_weapon_title.visible = not %Weapon.text.is_empty()
	%Attack.text = str(hero.get("attack", ""))
	%Health.text = str(hero.get("health", ""))
	%AttackLabel.visible = not %Attack.text.is_empty()
	%HealthLabel.visible = not %Health.text.is_empty()
	%Attributes.visible = %AttackLabel.visible or %HealthLabel.visible
	%Treasury.text = "%s золота" % account.gold if account.has("gold") else ""
	var remaining: Variant = hero.get("xp_to_next")
	%Remaining.text = "До следующего уровня · %d" % remaining if remaining != null else ""
	for label in [%Role, %Weapon, %Attack, %Health, %Remaining, %Treasury]:
		label.tooltip_text = label.text
		label.mouse_filter = MOUSE_FILTER_PASS
	_arrange()


func comparison(selected: int, replacing: bool, active_index: int) -> void:
	%After.text = "Вместо прежнего бонуса" if replacing else "После применения"
	%Next.visible = selected >= 0
	%Apply.accessibility_name = "Применить · " + %Next.text if selected >= 0 else "Применить"
	%After.visible = %Next.visible
	%Forecast.visible = false
	%Forecast.text = ""
	_restore_preview()
	for i in 2:
		var state: Label = [%State0, %State1][i]
		var row: Button = [%Option0, %Option1][i]
		var active := i == active_index
		var tone := UI.GOOD if active else UI.GOLD if selected == i else UI.MUTED
		state.add_theme_color_override("font_color", tone)
		for mode in UI.STATES:
			var chosen: bool = mode in ["pressed", "hover_pressed"]
			var hovered: bool = "hover" in mode
			var edge := Color("578874") if active else Color("375458")
			var fill := Color("133431") if active else Color("0d2429")
			if chosen or hovered:
				edge = UI.GOLD
				fill = Color("244937") if chosen else Color("21423f")
			var shell := UI.box(fill, edge)
			shell.border_width_left = 3 if chosen or active else 1
			row.add_theme_stylebox_override(mode, _corners(shell))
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
	# При удалении сцены mouse_exited приходит уже после отвязки имён %Option.
	if owner == null:
		return
	for row in [%Option0, %Option1]:
		if row.has_focus() and not row.disabled:
			_inspect(row)
			return
	for row in [%Option0, %Option1]:
		if row.visible and not row.disabled:
			_inspect(row)
			return


func _place(node: Control, rect: Rect2, font := 0) -> void:
	if font > 0:
		var px := roundi(font * _zoom)
		if node is Label and node.autowrap_mode == TextServer.AUTOWRAP_OFF:
			var face := node.get_theme_font("font")
			while px > 16 and face.get_multiline_string_size(node.text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x > rect.size.x:
				px -= 1
		if node.get_theme_font_size("font_size") != px:
			node.add_theme_font_size_override("font_size", px)
			node.update_minimum_size()
	node.position = rect.position
	node.size = rect.size


func _arrange() -> void:
	if not is_visible_in_tree() or not _picker: return
	var area: Vector2 = get_parent().size
	if area.x <= 0 or area.y <= 0: return
	var w := clampf(roundf(720.0 * area.x / area.y), 740, 1280)
	_compact = w < 1090
	size = Vector2(w, 720)
	scale = Vector2.ONE * minf(area.x / w, area.y / 720)
	position = (area - size * scale.x) * 0.5
	_zoom = clampf(1.0 / scale.x, 1.0, 1.25)
	_left = 0 if _compact else roundf(w * 0.25)
	_split = floorf(w * (0.445 if _compact else 0.6))
	_top = 220 if _compact else 80
	var pad := UI.padding(w)
	_place(%Back, Rect2(pad, 16, 104, 48), 16)
	var x: float = 316 if _compact else w / 2 - 182
	if _circle.visible:
		x = pad + 323
	_place(%Title, Rect2(pad + 124, 9, x - pad - 136, 60), 26 if _compact or _circle.visible else 32)
	var picker_width := w - 502 if _compact else 364.0
	if _circle.visible:
		picker_width = w - x - 536
	_place(_picker, Rect2(x, 16, picker_width, 48), 17)
	var battle_left := _picker.get_rect().end.x + 12
	_place(_battle, Rect2(battle_left, 16, 170 if _circle.visible else minf(196, w - 196 - battle_left), 48), 16)
	if _circle.visible:
		_place(_circle, Rect2(battle_left+182,16,164,48),16)
	_place(%Treasury, Rect2(w - 156, 12, 156 - pad, 54), 20)
	%Help.visible = not _picker.visible and %Treasury.text.is_empty()
	_place(%Help, Rect2(w - 422, 12, 390, 56), 15)
	_identity(w, pad)
	_attributes(pad)
	_bonus(w, pad)
	queue_redraw()


func _identity(w: float, pad: int) -> void:
	var nav: Array[Button] = []
	for button in [%Skills, _targets, _milestones]:
		if button.visible: nav.append(button)
	for label in [%HeroName, %Role, %HeroLevel]:
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT if _compact else HORIZONTAL_ALIGNMENT_CENTER
	if _compact:
		_place(_frame, Rect2(0, 80, 138, 140))
		_place(%HeroName, Rect2(148, 92, _split - 150, 46), 27)
		_place(%Role, Rect2(148, 138, _split - 150, 32), 17)
		_place(%HeroLevel, Rect2(148, 170, _split - 150, 32), 16)
		var x := w - pad
		for i in range(nav.size() - 1, -1, -1):
			var button := nav[i]
			var width := 146 if button == _targets else 106
			x -= width
			_place(button, Rect2(x, 123, width, 54), 16)
			x -= 10
	else:
		_place(_frame, Rect2(0, 80, _left, 410))
		_place(%HeroName, Rect2(16, 354, _left - 32, 58), 39)
		_place(%Role, Rect2(12, 412, _left - 24, 30), 18)
		_place(%HeroLevel, Rect2(12, 442, _left - 24, 30), 16)
		for i in nav.size():
			var button := nav[i]
			button.alignment = HORIZONTAL_ALIGNMENT_LEFT
			for mode in UI.STATES + ["focus"]:
				var skin := button.get_theme_stylebox(mode)
				skin.content_margin_left = 54
			_place(button, Rect2(pad, 504 + i * 64, _left - 2 * pad, 54), 18)


func _attributes(pad: int) -> void:
	var x := _left + pad
	var width := _split - x - pad
	var y := _top + (14 if _compact else 24)
	_place(%Attributes, Rect2(x, y, width, 40), 23)
	var locked: bool = %Inactive.visible
	y += 66 if locked and not _compact else 48
	for i in 2:
		_place([%AttackLabel, %HealthLabel][i], Rect2(x + 42, y, width - 130, 42), 18)
		_place([%Attack, %Health][i], Rect2(x + width - 86, y, 86, 42), 25)
		y += 46 if _compact else 66 if locked else 50
	_place(_weapon_title, Rect2(x, y, 86, 36), 16)
	_place(%Weapon, Rect2(x + 90, y, width - 90, 36), 17)
	_role_effect.visible = not _role_effect.text.is_empty() and (not _compact or locked)
	%Role.tooltip_text = %Role.text if _role_effect.visible else _role_effect.text
	var gap := 72 if locked and not _compact else 47
	var bottom := 528 if locked else 444
	if _role_effect.visible:
		_place(_role_effect, Rect2(x, y + gap, width, bottom - y - gap), 16)
		var px := _role_effect.get_theme_font_size("font_size")
		while px > 16 and _role_effect.get_line_count() > _role_effect.get_visible_line_count():
			px -= 1
			_role_effect.add_theme_font_size_override("font_size", px)
	_guild_box = Rect2(x, 535, width, 153)
	_guild()
	_xp_box = Rect2(_split + pad, 535, size.x - _split - 2 * pad, 153) if locked else Rect2(x, 448, width, 82)
	var top := _xp_box.position.y + (32 if locked else 0)
	if locked and %Remaining.text.is_empty():
		top += 20
	for label in [%Experience, %Remaining]:
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER if locked else HORIZONTAL_ALIGNMENT_LEFT
	_place(%Experience, Rect2(_xp_box.position.x, top + 4, _xp_box.size.x, 40), 21)
	_place(%Remaining, Rect2(_xp_box.position.x, top + 46, _xp_box.size.x, 34), 16)


func _guild() -> void:
	var x := _guild_box.position.x + 14
	var y := _guild_box.position.y + 10
	var width := _guild_box.size.x - 28
	var multiple: bool = "\n" in %Unlocks.text
	_place(%GuildName, Rect2(x + 44, y, width - 136, 40), 21)
	_place(%GuildLevel, Rect2(x, y + 43, width, 30), 15)
	_place(%Fame, Rect2(x + width - 88, y, 88, 40), 15)
	_place(%OpenTitle, Rect2(x, y + 78, width if %Unlocks.text.is_empty() else 92, 31), 15)
	_place(%Unlocks, Rect2(x + 94, y + 78, width - 94, 64 if multiple else 31), 15)


func _bonus(w: float, pad: int) -> void:
	var x := _split + pad
	var col := w - x - pad
	var center := x + col / 2
	var y := _top + (14 if _compact else 24)
	var closed: bool = %Inactive.visible and not %Current.visible
	%Section.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER if closed else HORIZONTAL_ALIGNMENT_LEFT
	_place(%Section, Rect2(x, y, col, 40), 24)
	_place(%Before, Rect2(x, y + 45, 88, 38), 17)
	_place(%Current, Rect2(x + 92, y + 45, col - 92, 38), 21)
	if %Inactive.visible:
		_emblem = Vector2(center, 340 if _compact else 258)
		if %Current.visible: _emblem.y += 30
		var title_y := _emblem.y + (48 if _compact else 72)
		_place(%Inactive, Rect2(x, title_y, col, 44), 26)
		%Hint.vertical_alignment = VERTICAL_ALIGNMENT_TOP
		# Короткое условие держим в две строки по центру под печатью.
		var span := minf(col - 12, roundf(236 * _zoom))
		_place(%Hint, Rect2(center - span / 2, title_y + 46, span, 530 - title_y - 46), 18)
		if %Hint.get_line_count() > 2:
			_place(%Hint, Rect2(x + 6, title_y + 46, col - 12, 530 - title_y - 46), 18)
	else:
		%Hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		var height := 55 if _compact else 72
		for i in 2:
			var offset := y + 94 + i * (height + 10)
			_place([%Option0, %Option1][i], Rect2(x, offset, col, height))
			_place([%Effect0, %Effect1][i], Rect2(46, 0, col - 175, height), 19)
			_place([%State0, %State1][i], Rect2(col - 124, 0, 110, height), 16)
		var top := 449 if _compact else 394
		_place(%Preview, Rect2(x, top, col, 90))
		_place(%After, Rect2(0, 0, col, 30), 16)
		_place(%Next, Rect2(0, 30, col, 48), 29)
		_place(%Forecast, Rect2(0, 30, col, 48), 29)
		_place(%Hint, Rect2(x, top + 78, col, 56 if _compact else 96), 16)
	var message_top := 652 if %Inactive.visible else (583 if _compact else 573)
	_place(%Message, Rect2(x, message_top, col, (708 if %Inactive.visible else 630) - message_top), 14)
	var half := floorf((col - 14) * 0.42)
	_place(%Cancel, Rect2(x, 634, half, 54), 17)
	_place(%Apply, Rect2(x + half + 14, 634, col - half - 14, 54), 18)


func _option_symbol(row: Button) -> void:
	var effect: String = %Effect0.text if row == %Option0 else %Effect1.text
	var health := effect.begins_with(%HealthLabel.text + " ")
	if not health and not effect.begins_with(%AttackLabel.text + " "):
		return
	Art.stat(row, Vector2(23, row.size.y / 2), health, Color("f49e96") if health else UI.GOLD, 0.86)


func _symbol(button: Button) -> void:
	if _compact:
		return
	var origin := Vector2(26, button.size.y / 2)
	var tone := UI.MUTED if button.disabled else UI.GOLD
	button.draw_set_transform(origin, 0)
	if button == _targets:
		for radius in [5, 11]:
			button.draw_arc(Vector2.ZERO, radius, 0, TAU, 48, tone, 1.5, true)
		button.draw_line(Vector2.ZERO, Vector2(12, -12), tone, 2, true)
	elif button == _milestones:
		button.draw_line(Vector2(-7, 12), Vector2(-7, -12), tone, 2, true)
		button.draw_polyline(PackedVector2Array([Vector2(-7, -10), Vector2(10, -10),
			Vector2(5, -4), Vector2(10, 2), Vector2(-7, 2)]), tone, 1.8, true)
	else:
		for side in [-1, 1]:
			button.draw_polyline(PackedVector2Array([Vector2(0, 10), Vector2(12 * side, 7),
				Vector2(12 * side, -10), Vector2(0, -7), Vector2(0, 10)]), tone, 1.6, true)
	button.draw_set_transform(Vector2.ZERO, 0)


func _draw() -> void:
	if _picker == null: return
	var w := size.x
	draw_rect(Rect2(Vector2.ZERO, size), Art.SHADE)
	draw_rect(Rect2(0, 0, w, 80), Color("101a20"))
	draw_rect(Rect2(_left, _top, _split - _left, 720 - _top), Color("111f24"))
	draw_polygon(PackedVector2Array([Vector2(_split, _top), Vector2(w, _top), size, Vector2(_split, 720)]),
		PackedColorArray([Color("123631"), Color("0c2829"), Color("091a1f"), Color("0d2627")]))
	draw_line(Vector2(0, 80), Vector2(w, 80), Color("a18553"))
	if _compact:
		draw_line(Vector2(0, _top), Vector2(w, _top), Color(UI.RULE, 0.8))
	if not %Treasury.text.is_empty():
		var length: float = %Treasury.get_theme_font("font").get_string_size(%Treasury.text,
				HORIZONTAL_ALIGNMENT_LEFT, -1, %Treasury.get_theme_font_size("font_size")).x
		draw_texture_rect(Art.GOLD, Rect2(%Treasury.get_rect().end.x - minf(length, %Treasury.size.x) - 38, 24, 30, 30), false)
	draw_style_box(_corners(UI.box(Color("15292f"), Color("304646"))), _guild_box)
	draw_texture_rect(Art.SEAL, Rect2(_guild_box.position + Vector2(12, 12), Vector2(36, 36)), false)
	if %AttackLabel.visible:
		Art.stat(self, Vector2(%AttackLabel.position.x - 26, %Attack.get_rect().get_center().y), false, UI.GOLD)
	if %HealthLabel.visible:
		Art.stat(self, Vector2(%HealthLabel.position.x - 26, %Health.get_rect().get_center().y), true, Color("f49e96"))
	if %Inactive.visible:
		Art.emblem(self, _emblem, 0.68 if _compact else 1.0)
		draw_style_box(_corners(UI.box(Color("12312f"), Color("29504b"))), _xp_box)
