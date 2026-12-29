extends Control

signal changed()
signal fullscreen_requested(enabled: bool)
signal campaigns_requested()
signal quit_requested()
signal closed()

const Interface := preload("res://r02/insignia/interface.gd")
const Navigation := preload("res://studio/navigation.gd")
const Mixer := preload("res://features/sound/mixer.gd")
const ControlsHelp := preload("controls_help.gd")
var muted := false
var _silent_launch := false
var _config: ConfigFile
var _ambience: Node
var _panel := Panel.new()
var _back := Button.new()
var _screen := Button.new()
var _unmute := Button.new()
var _campaigns := Button.new()
var _exit := Button.new()
var _controls: Button
var _help: ControlsHelp
var _status: Label
var _levels: Dictionary[String, HSlider] = {}
var _switches: Dictionary[String, Button] = {}
var _numbers: Dictionary[String, Label] = {}
var _saved := true
var _origin: Control
var _transition_click := preload("res://studio/desktop/transition_click.gd").new()


func _ready() -> void:
	hide()
	name = "Settings"
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	Interface.apply(self)
	var shade := ColorRect.new()
	shade.color = Color("050c13da")
	add_child(shade)
	shade.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	add_child(_panel)
	_panel.name = "Panel"
	_panel.size = Vector2(824, 552)
	_panel.set_anchors_and_offsets_preset(PRESET_CENTER, PRESET_MODE_KEEP_SIZE)
	var frame := StyleBoxFlat.new()
	frame.bg_color = Color("101f29")
	frame.border_color = Color("bc9357")
	frame.set_border_width_all(2)
	frame.set_corner_radius_all(10)
	_panel.add_theme_stylebox_override("panel", frame)
	_button(_back, "Back", "Назад · Esc", Rect2(36, 30, 108, 44), "back")
	_back.pressed.connect(leave)
	_label("Настройки", Rect2(168, 24, 376, 54), "title").name = "Title"
	_label("Для всех кампаний на этом компьютере", Rect2(168, 72, 376, 26), "note").name = "Subtitle"
	_controls = Button.new()
	_button(_controls, "Controls", "Управление", Rect2(556, 22, 232, 72))
	_controls.pressed.connect(_show_help)
	_help = ControlsHelp.new()
	add_child(_help)
	_help.returned.connect(_hide_help)
	get_window().size_changed.connect(_fit_entry)
	_label("Режим окна", Rect2(36, 106, 352, 52), "body")
	_button(_screen, "Fullscreen", "", Rect2(406, 106, 382, 52))
	_screen.toggle_mode = true
	_screen.toggled.connect(_mode_changed)
	_row("music", "Музыка", "Сопровождение во дворе и в бою", 180)
	_row("effects", "Звуки", "Удары, шаги, снаряжение и окружение", 272)
	_status = _label("", Rect2(36, 359, 752, 62), "note")
	_status.name = "Status"
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_button(_unmute, "Unmute", "Включить общий звук", Rect2(492, 365, 296, 50), "primary")
	_unmute.pressed.connect(_enable_sound)
	_unmute.hide()
	_button(_campaigns, "Campaigns", "Сменить кампанию", Rect2(36, 450, 364, 72))
	_button(_exit, "Quit", "Выйти из игры", Rect2(424, 450, 364, 72))
	for action in [_campaigns, _exit]:
		action.add_theme_font_size_override("font_size", 21)
	_campaigns.pressed.connect(campaigns_requested.emit)
	_exit.pressed.connect(quit_requested.emit)


func _put(node: Control, rect: Rect2) -> void:
	_panel.add_child(node)
	node.position = rect.position
	node.size = rect.size


func _label(text: String, rect: Rect2, role: String) -> Label:
	var label := Label.new()
	_put(label, rect)
	Interface.label(label, role)
	label.text = text
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return label


func _button(button: Button, id: String, text: String, rect: Rect2, role := "secondary") -> void:
	button.name = id
	button.text = text
	button.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	_put(button, rect)
	Interface.button(button, role)


func _row(key: String, caption: String, detail: String, y: int) -> void:
	var id := key.capitalize()
	_label(caption, Rect2(36, y, 195, 40), "body")
	_label(detail, Rect2(36, y + 46, 560, 30), "note")
	var slider := HSlider.new()
	slider.name = id
	slider.accessibility_name = caption + " · громкость"
	slider.step = 1
	slider.focus_mode = FOCUS_ALL
	slider.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	slider.scrollable = false
	_put(slider, Rect2(196, y, 334, 44))
	for state in ["slider", "grabber_area", "grabber_area_highlight"]:
		var track := StyleBoxFlat.new()
		track.bg_color = Color("35505c" if state == "slider" else Interface.BRASS[0])
		track.content_margin_top = 4
		track.content_margin_bottom = 4
		track.set_corner_radius_all(4)
		slider.add_theme_stylebox_override(state, track)
	_levels[key] = slider
	var percent := _label("", Rect2(540, y, 66, 44), "body")
	percent.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_numbers[key] = percent
	var toggle := Button.new()
	_button(toggle, id + "Mute", "", Rect2(624, y, 164, 48))
	toggle.toggle_mode = true
	_switches[key] = toggle
	slider.value_changed.connect(_volume.bind(key))
	toggle.toggled.connect(_mute_channel.bind(key))


func setup(config: ConfigFile, ambience: Node, silent: bool) -> void:
	_config = config
	_ambience = ambience
	_silent_launch = silent
	set_muted(silent)
	for key in _levels:
		_levels[key].set_value_no_signal(Mixer.level(config, key))
		_switches[key].set_pressed_no_signal(Mixer.disabled(config, key))
		_caption(key)


func set_muted(value: bool) -> void:
	muted = value or _silent_launch
	if _config == null:
		return
	Mixer.apply(_config, muted)
	if is_instance_valid(_ambience):
		_ambience.call("set_muted", muted)
	_message()


func _enable_sound() -> void:
	if _silent_launch or not muted or not _unmute.is_visible_in_tree():
		return
	set_muted(false)
	_navigate()
	_levels.music.grab_focus()
	changed.emit()


func _caption(key: String) -> void:
	var toggle := _switches[key]
	_numbers[key].text = "%d %%" % int(_levels[key].value)
	toggle.text = "Выключено" if toggle.button_pressed else "Включено"
	toggle.tooltip_text = "Включить с прежней громкостью" if toggle.button_pressed else "Выключить без сброса громкости"
	toggle.accessibility_name = ("Музыка" if key == "music" else "Звуки") + " · " + toggle.text


func _volume(value: float, key: String) -> void:
	_edit(key, key, int(value))


func _mute_channel(value: bool, key: String) -> void:
	_edit(key, key + "_muted", value)


func _edit(key: String, field: String, value: Variant) -> void:
	if _config == null:
		return
	_config.set_value("audio", field, value)
	_caption(key)
	Mixer.apply(_config, muted)
	changed.emit()


func _mode(enabled: bool) -> void:
	_screen.set_pressed_no_signal(enabled)
	_screen.text = "Во весь экран" if enabled else "В окне"
	_screen.tooltip_text = "Перейти в окно" if enabled else "Развернуть на весь экран"


func _mode_changed(enabled: bool) -> void:
	_mode(enabled)
	fullscreen_requested.emit(enabled)


func saved(ok: bool) -> void:
	_saved = ok
	_message()


func _message() -> void:
	_unmute.visible = muted and not _silent_launch
	_status.size.x = 436 if _unmute.visible else 752
	if not _saved:
		_status.text = "Не удалось сохранить настройки. Изменения действуют до выхода из игры."
	elif muted:
		_status.text = "Общий звук выключен. Выбранные уровни сохраняются."
	else:
		_status.text = "Настройки сохраняются автоматически. Стрелки ← → меняют громкость."


func open(fullscreen: bool) -> void:
	if not visible:
		_origin = get_viewport().gui_get_focus_owner()
	_mode(fullscreen)
	_message()
	show()
	_fit_entry()
	_navigate()
	_back.grab_focus()


func _fit_entry() -> void:
	if not is_inside_tree() or not is_visible_in_tree(): return
	var pixel := get_viewport().get_final_transform().get_scale().y
	if pixel <= 0.0: return
	_controls.add_theme_font_size_override("font_size", maxi(19,ceili(16.0/pixel)))


func _show_help() -> void:
	_panel.hide()
	_help.open()


func _hide_help() -> void:
	_help.hide()
	_panel.show()
	_controls.grab_focus()


func _navigate() -> void:
	Navigation.link([[_back, _controls], [_screen], [_levels.music, _switches.music], [_levels.effects, _switches.effects],
			[_unmute], [_campaigns, _exit]])


func leave() -> void:
	if not visible:
		return
	hide()
	_help.hide()
	_panel.show()
	var previous := _origin
	_origin = null
	closed.emit()
	if is_instance_valid(previous) and previous.is_visible_in_tree() and previous.focus_mode != FOCUS_NONE:
		previous.grab_focus()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		_transition_click.reset()


func _input(event: InputEvent) -> void:
	# Обе стороны перехода важны: под кнопкой может оказаться выход или импорт.
	if _transition_click.consume(event, self, _help.visible):
		get_viewport().set_input_as_handled()
		return
	if not is_visible_in_tree():
		return
	if event is InputEventKey and event.echo and event.is_action(&"ui_accept"):
		get_viewport().set_input_as_handled()
	elif _help.visible and event is InputEventKey and event.pressed and _help.handle(event):
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		if _help.visible: _hide_help()
		else: leave()
