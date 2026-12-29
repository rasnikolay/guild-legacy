extends Control

const UI := preload("res://studio/design/ui.gd")

# Личный лист использует готовые итоги из того же снимка, что и выбор героя.
const Portrait := preload("res://r02/progress/portrait.gd")
const Interface := preload("res://r02/insignia/interface.gd")
var _frame := Control.new()
var _portrait := Portrait.new(true, false, true)
var _picker: OptionButton
var _targets: Button
var _milestones: Button
var _zoom := 1.0
var _compact := false
var _split := 0.0
var _left := 0.0
var _top := 0.0


func mount(picker: OptionButton, targets: Button, milestones: Button) -> void:
	_picker = picker
	_targets = targets
	_milestones = milestones
	_frame.clip_contents = true
	_frame.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(_frame)
	move_child(_frame, 0)
	_frame.add_child(_portrait)
	var veil := Control.new()
	veil.mouse_filter = MOUSE_FILTER_IGNORE
	_frame.add_child(veil)
	veil.draw.connect(_shade.bind(veil))
	_frame.resized.connect(veil.queue_redraw)
	Interface.apply(self)
	for button in [%Back, %Option0, %Option1, %Skills, targets, milestones, %Cancel, %Apply]:
		Interface.button(button, "primary" if button == %Apply else "secondary")
	for label in [%Title, %HeroName, %Attack, %Health, %Section, %Effect0, %Effect1, %Current, %Next, %Forecast, %GuildName]:
		Interface.label(label, "title")
	var serif := UI.face("title").duplicate() as SystemFont
	serif.font_weight = 700
	for label in [%Title, %HeroName, %Attributes, %Section, %Next, %Forecast, %Current, %GuildName]:
		label.add_theme_font_override("font", serif)
		label.add_theme_color_override("font_color", UI.TITLE)
	for label in [%Title, %HeroLevel, %Attributes, %Treasury, %Section, %GuildLevel, %OpenTitle]:
		label.add_theme_color_override("font_color", UI.GOLD)
	for label in [%Before, %After, %Weapon, %Help, %Inactive]:
		label.add_theme_color_override("font_color", Interface.MUTED)
	for label in [%Next, %Forecast, %After, %Hint, %Message]:
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	for label in [%Treasury, %Attack, %Health, %Fame, %Current]:
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	%Next.add_theme_color_override("font_color", UI.GOOD)
	%Forecast.add_theme_color_override("font_color", UI.GOLD)
	for row in [%Option0, %Option1, %Skills, _targets, _milestones]:
		_flat_row(row)
	for link in [%Skills, _targets, _milestones]:
		link.draw.connect(_symbol.bind(link))
	for row in [%Option0, %Option1]:
		row.focus_entered.connect(_inspect.bind(row))
		row.mouse_entered.connect(_inspect.bind(row))
		row.mouse_exited.connect(_restore_preview)
	get_parent().resized.connect(_arrange)
	visibility_changed.connect(_arrange)
	_arrange()


func _flat_row(row: Button) -> void:
	for state in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		var plate := StyleBoxFlat.new()
		var selected: bool = state in ["pressed", "hover_pressed"]
		plate.bg_color = Color("234436") if selected else (Color("213631") if "hover" in state else Color.TRANSPARENT)
		plate.border_width_bottom = 1
		plate.border_width_left = 3 if selected else 0
		plate.border_color = UI.GOLD if selected else Color(UI.BRONZE, 0.4)
		row.add_theme_stylebox_override(state, plate)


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


func comparison(selected: int, replacing: bool) -> void:
	%After.text = "Вместо прежнего бонуса" if replacing else "После применения"
	%Next.visible = selected >= 0
	%After.visible = %Next.visible
	%Forecast.visible = false
	%Forecast.text = ""
	_restore_preview()
	for i in 2:
		var state: Label = [%State0, %State1][i]
		state.add_theme_color_override("font_color", UI.GOOD if i == selected else Interface.MUTED)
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


func _place(node: Control, x: float, y: float, w: float, h: float, font := 0) -> void:
	if font > 0:
		var px := roundi(font * _zoom)
		if node is Label and node.autowrap_mode == TextServer.AUTOWRAP_OFF:
			var face := node.get_theme_font("font")
			while px > font and face.get_multiline_string_size(node.text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x > w:
				px -= 1
		if node.get_theme_font_size("font_size") != px:
			node.add_theme_font_size_override("font_size", px)
			node.update_minimum_size()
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
	_split = floorf((_left + w - 24) / 2)
	_top = 164 if _compact else 72
	var col := _split - _left - 18
	var right := _split + 18
	_place(%Back, 32, 16, 110, 46, 16)
	_place(%Title, 158, 8, 164, 56, 25 if _compact else 27)
	_place(_picker, 334 if _compact else w/2 - 190, 16, 238 if _compact else 380, 48, 17)
	_place(%Treasury, w - 164, 12, 146, 48, 16)
	_place(%Help, w - 405, 12, 385, 48, 15)
	%Help.visible = not _picker.visible and %Treasury.text.is_empty()
	_identity()
	_place(%Attributes, _left, _top + 8, col, 39, 20)
	for i in 2:
		var y := _top + 48 + 44*i
		_place([%AttackLabel, %HealthLabel][i], _left + 44, y, col - 128, 42, 17)
		_place([%Attack, %Health][i], _left + col - 80, y, 72, 42, 20)
	_place(%Weapon, _left + 44, _top + 136, col - 44, 35, 16)
	_place(%Section, _left, _top + 177, col, 40, 20)
	var height := 67 if _compact else 90
	for i in 2:
		var y := _top + 217 + i * (height + 8)
		_place([%Option0, %Option1][i], _left, y, col, height)
		_place([%Effect0, %Effect1][i], 12, 0, col - 147, height, 18)
		_place([%State0, %State1][i], col - 132, 0, 120, height, 15)
	_place(%Inactive, _left, _top + 222, col, 48, 17)
	var lower := 528 if _compact else 500
	_place(%Experience, _left, lower, col, 34, 17)
	_place(%Remaining, _left, lower + 35, col, 30, 15)
	_guild(col)
	_place(%Before, right, _top + 15, 98, 56, 17)
	_place(%Current, right + 100, _top + 15, col - 100, 56, 20)
	_place(%Preview, right, _top + 222, col, 106)
	_place(%After, 0, 0, col, 36, 16)
	_place(%Next, 0, 37, col, 64, 30)
	_place(%Forecast, 0, 37, col, 64, 30)
	if %Inactive.visible:
		_place(%Hint, right, _top + 222, col, 146, 19)
	else:
		_place(%Hint, right, _top + 329, col, 88, 16)
	_place(%Message, right, 584, col, 46, 14)
	var actions := w - 32 - right
	var half := floorf((actions - 14) * 0.45)
	_place(%Cancel, right, 634, half, 54, 17)
	_place(%Apply, right + half + 14, 634, actions - half - 14, 54, 19)
	queue_redraw()


func _guild(col: float) -> void:
	var multiple: bool = "\n" in %Unlocks.text
	%Fame.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT if multiple else HORIZONTAL_ALIGNMENT_RIGHT
	if multiple:
		var half := floorf(col * 0.53)
		_place(%GuildName, _left, 607, half, 34, 19)
		_place(%GuildLevel, _left, 643, half, 29, 15)
		_place(%Fame, _left, 675, half, 33, 15)
		_place(%OpenTitle, _left + half + 8, 607, col - half - 8, 28, 15)
		_place(%Unlocks, _left + half + 8, 635, col - half - 8, 80, 15)
	else:
		_place(%GuildName, _left, 607, col - 100, 34, 19)
		_place(%GuildLevel, _left, 643, col, 29, 15)
		_place(%Fame, _left + col - 96, 607, 96, 34, 15)
		_place(%OpenTitle, _left, 675, col if %Unlocks.text.is_empty() else 92, 33, 15)
		_place(%Unlocks, _left + 96, 675, col - 96, 33, 15)


func _identity() -> void:
	var nav: Array[Button] = []
	for button in [%Skills, _targets, _milestones]:
		if button.visible:
			nav.append(button)
	for label in [%HeroName, %HeroLevel, %Role]:
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT if _compact else HORIZONTAL_ALIGNMENT_CENTER
	if _compact:
		_place(_frame, 0, 72, 98, 92)
		_place(%HeroName, 108, 72, 164, 34, 20)
		_place(%Role, 108, 106, 164, 27, 15)
		_place(%HeroLevel, 108, 133, 164, 28, 15)
		var x := 278.0
		for button in nav:
			var width := 160 if button == _targets else 124
			_place(button, x, 88, width, 60, 16)
			x += width + 10
	else:
		_place(_frame, 0, 72, 326, 431)
		_place(%HeroName, 10, 368, 306, 57, 34)
		_place(%Role, 10, 427, 306, 32, 18)
		_place(%HeroLevel, 10, 459, 306, 34, 16)
		for i in nav.size():
			_place(nav[i], 32, 508 + i * 64, 282, 52, 18)
	# Используем действующую фигуру и снаряжение из двора. Кадрируем только фон.
	var factor := _frame.size.y / 280
	_portrait.scale = Vector2.ONE * factor
	_portrait.position = (_frame.size - _portrait.size * factor) / 2


func _shade(veil: Control) -> void:
	var w := _frame.size.x
	var h := _frame.size.y
	if h < 150:
		return
	var edge := Color("091b19")
	veil.draw_polygon(PackedVector2Array([Vector2(0, h * 0.48), Vector2(w, h * 0.48), Vector2(w, h), Vector2(0, h)]),
		PackedColorArray([Color(edge, 0), Color(edge, 0), edge, edge]))
	veil.draw_polygon(PackedVector2Array([Vector2(0, h * 0.55), Vector2(w, h * 0.55), Vector2(w, h), Vector2(0, h)]),
		PackedColorArray([Color(edge, 0), Color(edge, 0), Color(edge, 0.68), Color(edge, 0.68)]))


func _symbol(button: Button) -> void:
	if _compact:
		return
	var origin := Vector2(32, button.size.y / 2)
	var tone := UI.MUTED if button.disabled else UI.GOLD
	button.draw_set_transform(origin, 0)
	if button == _targets:
		for radius in [5, 11]:
			button.draw_arc(Vector2.ZERO, radius, 0, TAU, 48, tone, 1.5, true)
		button.draw_line(Vector2.ZERO, Vector2(12,-12), tone, 2, true)
	elif button == _milestones:
		button.draw_line(Vector2(-7,12), Vector2(-7,-12), tone, 2, true)
		button.draw_polyline(PackedVector2Array([Vector2(-7,-10), Vector2(10,-10),
			Vector2(5,-4), Vector2(10,2), Vector2(-7,2)]), tone, 1.8, true)
	else:
		for side in [-1, 1]:
			button.draw_polyline(PackedVector2Array([Vector2(0,10), Vector2(12*side,7),
				Vector2(12*side,-10), Vector2(0,-7), Vector2(0,10)]), tone, 1.6, true)
	button.draw_set_transform(Vector2.ZERO, 0)


func _draw() -> void:
	if _picker == null:
		return
	var w := size.x
	var edge := 0 if _compact else 326
	draw_rect(Rect2(Vector2.ZERO, size), Color("10231f"))
	draw_rect(Rect2(0, 0, w, 72), Color("241b15"))
	draw_rect(Rect2(edge, _top, _split - edge, 720 - _top), Color("1b1b16"))
	draw_polygon(PackedVector2Array([Vector2(_split,_top),Vector2(w,_top),size,Vector2(_split,720)]),
		PackedColorArray([Color("123631"),Color("0c2626"),Color("08191c"),Color("0c2524")]))
	for y in [0, 72, _top]:
		draw_line(Vector2(0,y), Vector2(w,y), Color(UI.BRONZE,0.9))
	for x in [edge, _split]:
		draw_line(Vector2(x,_top), Vector2(x,720), Color(UI.BRONZE,0.62))
	draw_line(Vector2(_left,600), Vector2(_split - 18,600), UI.RULE)
	draw_line(Vector2(_split+18,_top+78),Vector2(w-24,_top+78),Color(UI.BRONZE,0.75))
	for heading in [%Attributes, %Section]:
		if heading.visible:
			var face: Font = heading.get_theme_font("font")
			var length := face.get_string_size(heading.text,HORIZONTAL_ALIGNMENT_LEFT,-1,heading.get_theme_font_size("font_size")).x
			var y: float = heading.get_rect().get_center().y
			draw_line(Vector2(_left+length+16,y), Vector2(_split-18,y), Color(UI.BRONZE,0.47))
	_emblem(Vector2((_split+w)/2, _top + 153))
	if %AttackLabel.visible:
		_sword(Vector2(_left+19, %Attack.get_rect().get_center().y), UI.GOLD)
	if %HealthLabel.visible:
		var p := Vector2(_left+19, %Health.get_rect().get_center().y)
		draw_polyline(PackedVector2Array([p + Vector2(0,10),p + Vector2(-11,-1),p + Vector2(-11,-7),
			p + Vector2(-6,-10),p + Vector2(0,-6),p + Vector2(6,-10),p + Vector2(11,-7),
			p + Vector2(11,-1),p + Vector2(0,10)]), UI.GOOD, 1.8, true)
	if not %Weapon.text.is_empty():
		_sword(Vector2(_left+19, %Weapon.get_rect().get_center().y), Interface.MUTED)


func _sword(p: Vector2, tone: Color) -> void:
	draw_line(p + Vector2(-10,10), p + Vector2(9,-9), tone, 3, true)
	draw_line(p + Vector2(-10,1), p + Vector2(-1,10), tone, 2, true)
	draw_colored_polygon(PackedVector2Array([p + Vector2(2,-8), p + Vector2(11,-11), p + Vector2(8,-2)]), tone)


func _emblem(p: Vector2) -> void:
	for i in 10:
		draw_circle(p, 54 - i*4, Color(UI.GOLD,0.022))
	for radius in [36, 40]:
		draw_arc(p, radius, 0, TAU, 80, UI.GOLD, 1.2, true)
	for direction in [-1, 1]:
		var stem := p + Vector2(direction*39, 17)
		for i in 4:
			var end := stem + Vector2(13*direction, -2 - i*3)
			draw_line(stem, end, UI.GOLD, 1, true)
			for side in [-1,1]:
				var middle := stem.lerp(end, 0.5)
				var tip := middle + Vector2(direction*(6+side*5), side*12)
				var normal := (tip - middle).orthogonal().normalized() * 3.0
				var center := middle.lerp(tip, 0.42)
				draw_colored_polygon(PackedVector2Array([middle, center + normal, tip, center - normal]), Color(UI.GOLD,0.85))
			stem = end
		draw_circle(stem + Vector2(direction*7,-3), 2, UI.GOLD)
	var star := PackedVector2Array()
	for i in 17:
		var r := 28 if i % 4 == 0 else (18 if i % 2 == 0 else 8)
		star.append(p + Vector2.from_angle(i*PI/8) * r)
	draw_polyline(star, UI.GOOD if %Next.visible else UI.GOLD, 2.2, true)
	draw_circle(p, 4, UI.GOLD)
