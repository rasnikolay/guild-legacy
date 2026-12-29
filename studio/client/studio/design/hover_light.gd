extends RefCounted

## У кнопки временно меняется только её собственная заливка. Чужой стиль,
## заданный при перестроении страницы, всегда важнее незаконченного перехода.
const DURATION := 0.15
var _moving: Array[Fade] = []
var _over: Button


class Fade:
	var button: Button
	var lit: bool
	var phase: float
	var state: StringName
	var base: StyleBox
	var highlight: StyleBox
	var local: StyleBox
	var original: StyleBox

	func _init(target: Button, entering: bool, at: float) -> void:
		button = target
		lit = entering
		phase = at
		var active := button.toggle_mode and button.button_pressed
		var idle: StringName = &"pressed" if active else &"normal"
		var hot: StringName = &"hover_pressed" if active else &"hover"
		base = button.get_theme_stylebox(idle)
		highlight = button.get_theme_stylebox(hot)
		if base==highlight or not ((base is StyleBoxFlat and highlight is StyleBoxFlat)
				or (base is StyleBoxTexture and highlight is StyleBoxTexture)): return
		state = hot if lit else idle
		var to := highlight if lit else base
		if button.has_theme_stylebox_override(state): original = to
		local = to.duplicate()
		button.add_theme_stylebox_override(state,local)

	func step(delta: float) -> bool:
		if local==null or not is_instance_valid(button) or not button.is_visible_in_tree() or button.disabled \
				or button.get_theme_stylebox(state)!=local: return false
		phase = move_toward(phase,1.0 if lit else 0.0,delta / DURATION)
		if (lit and phase>=1.0) or (not lit and phase<=0.0): return false
		var t := smoothstep(0.0,1.0,phase)
		if local is StyleBoxFlat:
			local.bg_color = base.bg_color.lerp(highlight.bg_color,t)
			local.border_color = base.border_color.lerp(highlight.border_color,t)
			local.shadow_color = base.shadow_color.lerp(highlight.shadow_color,t)
		else:
			local.modulate_color = base.modulate_color.lerp(highlight.modulate_color,t)
		return true

	func restore() -> void:
		if local==null or not is_instance_valid(button) or button.get_theme_stylebox(state)!=local: return
		if original: button.add_theme_stylebox_override(state,original)
		else: button.remove_theme_stylebox_override(state)


func _begin(button: Button, lit: bool) -> void:
	if not is_instance_valid(button): return
	var phase := 0.0 if lit else 1.0
	for fade in _moving:
		if fade.button==button:
			phase=fade.phase
			fade.restore()
			_moving.erase(fade)
			break
	if not button.is_visible_in_tree() or button.disabled or button.has_meta(&"yard_light"): return
	_moving.append(Fade.new(button,lit,phase))


func advance(viewport: Viewport, delta: float, reduced: bool) -> void:
	var item := viewport.gui_get_hovered_control()
	while item and not item is Button and item.mouse_filter!=Control.MOUSE_FILTER_STOP:
		item=item.get_parent_control()
	var button := item as Button
	if button and (button.disabled or button.has_meta(&"yard_light")): button=null
	if reduced:
		for fade in _moving: fade.restore()
		_moving.clear()
		_over = button
		return
	if not is_instance_valid(_over): _over=null
	if _over!=button:
		_begin(_over,false)
		_begin(button,true)
		_over=button
	for i in range(_moving.size()-1,-1,-1):
		if not _moving[i].step(delta):
			_moving[i].restore()
			_moving.remove_at(i)
