extends Control

signal changed()
signal fullscreen_requested(enabled: bool)
signal campaigns_requested()
signal quit_requested()
signal closed()

const UI := preload("res://studio/design/ui.gd")
enum Section { SOUND, CONTROLS, SCREEN }
const Navigation := preload("res://studio/navigation.gd")
const Mixer := preload("res://features/sound/mixer.gd")
const ControlsHelp := preload("controls_help.gd")
const MOTION_LABEL := "Меньше движения"
var muted := false
var reduced_motion: bool:
	get: return _motion != null and _motion.button_pressed
var _silent_launch := false
var _config: ConfigFile
var _ambience: Node
var _panel := Panel.new()
var _back := Button.new()
var _screen := Button.new()
var _motion: Button
var _parallax := Button.new()
var parallax: bool:
	get: return _parallax.button_pressed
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


var _section := Section.SOUND
var _sound := Button.new()
var _display := Button.new()
var _content := Panel.new()
var _title := UI.label("Настройки","page")
var _subtitle := UI.label("Для всех кампаний","text",UI.MUTED)
var _audio := Control.new()
var _picture := TextureRect.new()
var _view := Panel.new()
var _resolution := UI.label("","text",UI.MUTED)
var _rows := {}
var _aspect := -1


func _ready() -> void:
	hide()
	name = "Settings"
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	theme = UI.theme_for()
	var shade := ColorRect.new()
	shade.color = Color("030e18a6")
	shade.material = ShaderMaterial.new()
	shade.material.shader = preload("res://studio/design/scrim.gdshader")
	add_child(shade)
	shade.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	add_child(_panel)
	_panel.name = "Panel"
	UI.frame_panel(_panel,42)
	_panel.add_child(_content)
	_content.add_theme_stylebox_override("panel",UI.curved_box(Color("05151ecc"),Color.TRANSPARENT,30,0))
	_button(_back,"Back","",0)
	_back.accessibility_name = "Назад"
	_back.tooltip_text = "Назад"
	_back.pressed.connect(leave)
	_title.name = "Title"
	_subtitle.name = "Subtitle"
	_panel.add_child(_title)
	_panel.add_child(_subtitle)
	_controls = Button.new()
	_button(_sound,"Sound","Звук",1)
	_button(_controls,"Controls","Управление",2)
	_button(_display,"Screen","Экран",3)
	var tabs := [_sound,_controls,_display]
	for index in tabs.size():
		var tab: Button = tabs[index]
		tab.toggle_mode = true
		tab.pressed.connect(_select.bind(index))
	_help = ControlsHelp.new()
	_panel.add_child(_help)
	_panel.add_child(_help.search)
	var glass := _illustration(8,_help.search)
	_place(glass,14,13,18,18)
	_panel.add_child(_audio)
	_row("music","Музыка","Сопровождение во дворе и в бою",4)
	_row("effects","Звуки","Удары, шаги и звуки окружения",5)
	_status = UI.label("","text",UI.MUTED)
	_status.name = "Status"
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.clip_text = true
	_panel.add_child(_status)
	_button(_unmute,"Unmute","Включить общий звук")
	_unmute.pressed.connect(_enable_sound)
	_picture.texture = preload("res://studio/desktop/yard/yard.png")
	_picture.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_picture.mouse_filter = MOUSE_FILTER_IGNORE
	_view.add_theme_stylebox_override("panel",UI.curved_box(Color.WHITE,Color.TRANSPARENT,30,0))
	_view.clip_children = CanvasItem.CLIP_CHILDREN_ONLY
	_view.mouse_filter = MOUSE_FILTER_IGNORE
	_panel.add_child(_view)
	_view.add_child(_picture)
	_picture.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_panel.add_child(_resolution)
	_resolution.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_button(_screen,"Fullscreen","",9)
	_screen.toggle_mode = true
	_screen.toggled.connect(_mode_changed)
	_motion = Button.new()
	_button(_motion,"Motion",MOTION_LABEL)
	_motion.toggle_mode = true
	_motion.tooltip_text = "Двор и меню"
	_motion.accessibility_description = _motion.tooltip_text
	_motion.toggled.connect(_motion_changed)
	_button(_parallax,"Parallax","Параллакс")
	_parallax.toggle_mode = true
	_parallax.toggled.connect(_parallax_changed)
	_button(_campaigns,"Campaigns","Сменить кампанию",6)
	_button(_exit,"Quit","Выйти из игры",7)
	_campaigns.pressed.connect(campaigns_requested.emit)
	_exit.pressed.connect(quit_requested.emit)
	resized.connect(_layout)
	get_window().size_changed.connect(_layout)


func _illustration(index: int, parent: Control) -> TextureRect:
	var picture := TextureRect.new()
	picture.mouse_filter = MOUSE_FILTER_IGNORE
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.texture = UI.menu_icon(index)
	parent.add_child(picture)
	return picture


func _button(button: Button, id: String, caption: String, icon := -1, parent: Control = _panel) -> void:
	button.name = id
	button.text = caption
	button.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	button.theme_type_variation = UI.button_variant("tab")
	button.add_theme_constant_override("h_separation",12)
	button.add_theme_constant_override("icon_max_width",23)
	if icon>=0: button.icon = UI.menu_icon(icon)
	if caption.is_empty(): button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var plain := icon in [0,1,2,3,6,7]
	for state in ["normal","hover","pressed","hover_pressed","focus"]:
		var fill := Color.TRANSPARENT if plain else Color("15303a")
		var edge := Color.TRANSPARENT if plain else UI.RULE
		if state=="pressed" or state=="hover_pressed":
			fill = Color("604526a0") if plain else Color("13262d")
			edge = UI.BRONZE
		if "hover" in state:
			fill = Color("2c484f") if state=="hover" else Color("684b29a0")
		if state=="focus":
			fill = Color.TRANSPARENT
			edge = UI.FOCUS
		var frame := UI.curved_box(fill,edge,18,2 if state=="focus" else 1)
		if icon>0:
			frame.content_margin_left = 14
			frame.content_margin_right = 14
		button.add_theme_stylebox_override(state,frame)
	button.add_theme_color_override("font_color",UI.INK if plain else UI.TITLE)
	for color in ["font_hover_color","font_pressed_color","font_hover_pressed_color","font_focus_color"]:
		button.add_theme_color_override(color,UI.GOLD)
	parent.add_child(button)


func _thumb(highlighted: bool) -> GradientTexture2D:
	var texture := GradientTexture2D.new()
	texture.width = 26
	texture.height = 26
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = Vector2(0.5,0.5)
	texture.fill_to = Vector2(1,0.5)
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0,0.42,0.48,0.59,0.64,0.75,0.81,1.0])
	var metal := UI.FOCUS if highlighted else UI.GOLD
	gradient.colors = PackedColorArray([Color("ffefb9"),metal,UI.BRONZE,Color("422e14"),metal,metal,
			Color("070e14c0"),Color("070e1400")])
	texture.gradient = gradient
	return texture


func _row(key: String, caption: String, description: String, index: int) -> void:
	var id := key.capitalize()
	var symbol := _illustration(index,_audio)
	var label := UI.label(caption,"item")
	var detail := UI.label(description,"text",UI.MUTED)
	_audio.add_child(label)
	_audio.add_child(detail)
	_rows[key] = [symbol,label,detail]
	var slider := HSlider.new()
	slider.name = id
	slider.accessibility_name = caption + " · громкость"
	slider.step = 1
	slider.focus_mode = FOCUS_ALL
	slider.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	slider.scrollable = false
	slider.add_theme_icon_override("grabber",_thumb(false))
	slider.add_theme_icon_override("grabber_highlight",_thumb(true))
	_audio.add_child(slider)
	for state in ["slider","grabber_area","grabber_area_highlight"]:
		var track := UI.box(Color("294650") if state=="slider" else UI.GOLD,Color.TRANSPARENT,0)
		track.content_margin_top = 4
		track.content_margin_bottom = 4
		slider.add_theme_stylebox_override(state,track)
	slider.add_theme_stylebox_override("focus",UI.curved_box(Color.TRANSPARENT,UI.BRONZE,12))
	_levels[key] = slider
	var percent := UI.label("","amount",UI.GOLD)
	_audio.add_child(percent)
	percent.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_numbers[key] = percent
	var toggle := Button.new()
	_button(toggle,id+"Mute","",-1,_audio)
	toggle.toggle_mode = true
	_switches[key] = toggle
	slider.value_changed.connect(_volume.bind(key))
	toggle.toggled.connect(_mute_channel.bind(key))


func setup(config: ConfigFile, ambience: Node, silent: bool) -> void:
	_config = config
	var reduced: Variant = config.get_value("window","reduced_motion",false)
	_motion.set_pressed_no_signal(reduced is bool and reduced)
	var parallax_value: Variant = config.get_value("window","parallax",true)
	_parallax.set_pressed_no_signal(parallax_value is bool and parallax_value)
	_motion_caption()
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
	toggle.accessibility_description = "Включить с прежней громкостью" if toggle.button_pressed else "Выключить без сброса громкости"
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
	_screen.text = "Перейти в окно" if enabled else "Во весь экран"
	_screen.icon = UI.menu_icon(9 if enabled else 10)
	_screen.icon_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_screen.accessibility_name = _screen.text
	_layout()


func _mode_changed(enabled: bool) -> void:
	_mode(enabled)
	fullscreen_requested.emit(enabled)


func _parallax_changed(enabled: bool) -> void:
	_config.set_value("window","parallax",enabled)
	_motion_caption()
	changed.emit()


func _motion_caption() -> void:
	var enabled := _motion.button_pressed
	_motion.text = MOTION_LABEL + ("  ·  Вкл." if enabled else "  ·  Выкл.")
	_motion.accessibility_name = MOTION_LABEL + (" · Включено" if enabled else " · Выключено")
	_parallax.disabled = enabled
	var status := "Вкл." if parallax else "Выкл."
	if enabled and parallax:
		status = "Пауза"
	_parallax.text = "Параллакс  ·  " + status
	_parallax.accessibility_name = _parallax.text
	_parallax.tooltip_text = ("Параллакс приостановлен, пока включено «Меньше движения»." if enabled
			else "Планы смещаются с разной скоростью во дворе, на террасе и на панорамах глав.")
	_parallax.accessibility_description = _parallax.tooltip_text
	if is_node_ready():
		_navigate()


func _motion_changed(enabled: bool) -> void:
	_config.set_value("window","reduced_motion",enabled)
	_motion_caption()
	changed.emit()


func saved(ok: bool) -> void:
	_saved = ok
	_message()


func _message() -> void:
	if not _saved:
		_status.text = "Не удалось сохранить настройки. Изменения действуют до выхода из игры."
	elif muted:
		_status.text = "Общий звук выключен. Громкость сохранится."
	else:
		_status.text = "Изменения сохраняются автоматически."
	_status.add_theme_color_override("font_color",UI.MUTED if _saved else UI.WARN)
	_layout()


func open(fullscreen: bool) -> void:
	if not visible:
		_origin = get_viewport().gui_get_focus_owner()
		_aspect = get_window().content_scale_aspect
		get_window().content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	_mode(fullscreen)
	_help.reset()
	show()
	_select(Section.SOUND)
	_back.grab_focus()


func _select(section: int) -> void:
	_section = section
	for tab: Button in [_sound,_controls,_display]:
		tab.set_pressed_no_signal(tab==[_sound,_controls,_display][section])
	_audio.visible = section==Section.SOUND
	_help.visible = section==Section.CONTROLS
	_help.search.visible = _help.visible
	_view.visible = section==Section.SCREEN
	_resolution.visible = _view.visible
	_screen.visible = _view.visible
	_motion.visible = _view.visible
	_parallax.visible = _view.visible
	_message()


func _place(node: Control, x: float, y: float, w: float, h: float) -> void:
	node.position = Vector2(x,y).round()
	node.size = Vector2(w,h).round()


func _layout() -> void:
	if not is_visible_in_tree() or not is_node_ready(): return
	var pixel := get_viewport().get_final_transform().get_scale()
	if pixel.x<=0 or pixel.y<=0: return
	var zoom := get_window().content_scale_factor
	var area := size*pixel / zoom
	var factor := minf(1.0, minf(area.x/588.0,area.y/552.0))
	_panel.scale = Vector2.ONE * (factor*zoom) / pixel
	_panel.size = (size / _panel.scale - Vector2(28,24)).min(Vector2(1020,610)).floor()
	_panel.position = (size - _panel.size*_panel.scale)*0.5
	var w := _panel.size.x
	var h := _panel.size.y
	var narrow := w<820
	var edge := 16 if narrow else 22
	var top := 84 if narrow else 98
	_place(_back,edge,top*0.5-23,46,46)
	_place(_title,edge+66,top*0.5-35,204,44)
	_place(_subtitle,edge+66,top*0.5+7,204,26)
	var search_width := minf(338,w-edge-298)
	_place(_help.search,w-edge-search_width,top*0.5-22,search_width,44)
	var tabs := [_sound,_controls,_display]
	for index in 3:
		var tab: Button = tabs[index]
		tab.alignment = HORIZONTAL_ALIGNMENT_CENTER if narrow else HORIZONTAL_ALIGNMENT_LEFT
		if narrow:
			var width := (w-edge*2-12)/3
			_place(tab,edge+index*(width+6),top,width,46)
		else:
			_place(tab,edge,top+index*62,226,54)
	for action in [_campaigns,_exit]:
		action.alignment = HORIZONTAL_ALIGNMENT_CENTER if narrow else HORIZONTAL_ALIGNMENT_LEFT
		if narrow:
			var width := (w-edge*2-12)/2
			_place(action,edge if action==_campaigns else edge+width+12,h-edge-46,width,46)
		else:
			_place(action,edge,h-edge-(106 if action==_campaigns else 50),226,50)
	var left := edge if narrow else 266
	var y := top + (56 if narrow else 0)
	var end := h-edge-(56 if narrow else 0)
	_place(_content,left,y,w-left-edge,end-y)
	var inset := 22 if narrow else 32
	var x := left+inset
	var width := w-edge-inset-x
	var height := end-y
	var banner := 0 if _saved or _audio.visible else 56
	_status.visible = _audio.visible or not _saved
	_unmute.visible = _audio.visible and muted and not _silent_launch
	var note_width := width-218 if _unmute.visible else width
	_status.size.x = note_width
	_place(_status,x,end-72,note_width,64)
	_place(_unmute,x+width-206,end-68,206,48)
	_place(_help,x,y+10,width+inset-7,height-20-banner)
	if _audio.visible:
		_place(_audio,x,y,width,height)
		_layout_audio(width,height)
	if _screen.visible:
		var view_height := height-140-banner
		var image_width := minf(width,view_height*16.0/9.0)
		_place(_view,x+(width-image_width)*0.5,y+24,image_width,view_height)
		var resolution := get_window().size
		var mode := "Во весь экран" if _screen.button_pressed else "В окне"
		_resolution.text = "%s   ·   %d × %d" % [mode,resolution.x,resolution.y]
		_place(_resolution,x,y+view_height+30,width,30)
		var flank := floorf((width - 20) * 0.30)
		var baseline := end-72-banner
		_place(_screen,x,baseline,flank,48)
		_place(_motion,x+flank+10,baseline,width-2*flank-20,48)
		_place(_parallax,x+width-flank,baseline,flank,48)
	_navigate()


func _layout_audio(width: float,height: float) -> void:
	var step := minf((height-74)/2,162)
	var y := maxf(10,(height-74-step*2)*0.38 + (step-104)*0.45)
	for key in ["music","effects"]:
		var row: Array = _rows[key]
		_place(row[0],0,y+3,26,26)
		_place(row[1],40,y,width-200,32)
		_place(row[2],40,y+32,width-182,24)
		_place(_switches[key],width-132,y+3,132,44)
		_place(_levels[key],0,y+60,width-98,44)
		_place(_numbers[key],width-92,y+60,92,44)
		y+=step


func _navigate() -> void:
	Navigation.link([[_back],[_sound,_controls,_display],[_help.search],[_help],[_screen,_motion,_parallax],
			[_levels.music,_switches.music],[_levels.effects,_switches.effects],[_unmute],[_campaigns,_exit]])


func _restore_aspect() -> void:
	if _aspect>=0 and is_inside_tree():
		get_window().content_scale_aspect = _aspect as Window.ContentScaleAspect
		_aspect = -1


func leave() -> void:
	if not visible: return
	hide()
	_restore_aspect()
	var previous := _origin
	_origin = null
	closed.emit()
	if is_instance_valid(previous) and previous.is_visible_in_tree() and previous.focus_mode != FOCUS_NONE:
		previous.grab_focus()


func _exit_tree() -> void:
	_restore_aspect()


func _notification(what: int) -> void:
	if what==NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		_transition_click.reset()


func _input(event: InputEvent) -> void:
	if _transition_click.consume(event,self,_help.visible,_screen.visible):
		get_viewport().set_input_as_handled()
		return
	if not is_visible_in_tree() or not event is InputEventKey or not event.pressed: return
	if _help.search.has_focus() and (_help.search.has_ime_text() or _help.search.is_menu_visible()): return
	if event.echo and event.is_action(&"ui_accept"):
		get_viewport().set_input_as_handled()
	elif event.is_command_or_control_pressed() and (event.keycode==KEY_F or event.physical_keycode==KEY_F):
		get_viewport().set_input_as_handled()
		_select(Section.CONTROLS)
		_help.search.grab_focus()
		_help.search.select_all()
	elif _help.visible and event.keycode==KEY_DOWN and (_help.search.has_focus() or _controls.has_focus()):
		get_viewport().set_input_as_handled()
		_help.grab_focus()
	elif _help.visible and _help.handle(event):
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		leave()
	elif event.keycode in [KEY_LEFT,KEY_RIGHT]:
		var tabs := [_sound,_controls,_display]
		var at := tabs.find(get_viewport().gui_get_focus_owner())
		if at<0: return
		get_viewport().set_input_as_handled()
		var index := posmod(at+(1 if event.keycode==KEY_RIGHT else -1),tabs.size())
		_select(index)
		tabs[index].grab_focus()
