extends SceneTree

const UI := preload("res://studio/design/ui.gd")
const ChapterSkin := preload("res://studio/chapters/skin.gd")
const Interface := preload("res://r02/insignia/interface.gd")
const Room := preload("res://studio/design/room.gd")
var failed := false

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	_tokens()
	_buttons()
	_adapters()
	_negative_examples()
	if not failed: print("DESIGN_CONTRACT_OK")
	quit(1 if failed else 0)

func _expect(condition: bool, clue: String) -> void:
	if not condition:
		failed = true
		push_error(clue)

func _tokens() -> void:
	var colors := [UI.DARK,UI.PANEL,UI.FIELD,UI.INK,UI.MUTED,UI.TITLE,UI.GOLD,UI.BRONZE,UI.FOCUS,UI.RULE,UI.GOOD,UI.WARN]
	var css := ["07131d","10232e","081822","f5f0e5","b6c6ca","fff0d1","efc987","96794e","ffe2a3","3a5059","98e3cc","ffb099"]
	for i in css.size():
		_expect(colors[i] == Color(css[i]), "ui.gd · цвет #%s должен совпадать с guild.css" % css[i])
	_expect([UI.STEP,UI.TIGHT,UI.GAP,UI.INSET,UI.BLOCK,UI.PAD,UI.RADIUS] == [4,8,12,16,24,32,4],
		"ui.gd · проверьте шаги сетки и радиус по guild.css")
	_expect([UI.HIT,UI.ACTION,UI.INPUT,UI.FORM,UI.CHOICE,UI.LIST] == [40,48,52,480,624,752],
		"ui.gd · проверьте цели и ширины по system.md")
	_expect([UI.padding(520),UI.padding(760),UI.padding(761)] == [16,24,32], "ui.gd · границы полей окна")
	for role in ["page","title","item","control","text","note","key","number"]:
		var node := UI.label("Ширина",role)
		root.add_child(node)
		var sizes := {"page":32,"title":28,"item":22,"control":16,"text":16,"note":14,"key":14,"number":16}
		_expect(node.get_theme_font_size("font_size") == sizes[role], "ui.gd · TYPE." + role)
		_expect(node.get_theme_font("font") == UI.face(role), "ui.gd · face(" + role + ")")
		node.free()
	var digits := UI.face("number")
	_expect(digits.get_string_size("111").x == digits.get_string_size("888").x,
		"ui.gd · face(number) должна сохранять ширину цифр")

# Применяется явно к общему действию, без обхода иллюстраций и авторских сцен.
static func inspect_button(b: Button, role: String) -> PackedStringArray:
	var issues := PackedStringArray()
	var prefix := "%s · UI.button(..., %s) · " % [b.name,role]
	if b.custom_minimum_size.y < UI.ACTION: issues.append(prefix + "высота от UI.ACTION")
	if b.focus_mode != Control.FOCUS_ALL: issues.append(prefix + "нужен FOCUS_ALL")
	if b.get_theme_font_size("font_size") != UI.TYPE.control.x: issues.append(prefix + "размер TYPE.control")
	var ring := b.get_theme_stylebox("focus") as StyleBoxFlat
	if not ring or ring.draw_center or ring.border_color != UI.FOCUS or ring.border_width_left < 2:
		issues.append(prefix + "восстановите UI.ring()")
	for state: String in UI.STATES:
		var variant := "Guild" + role.capitalize()
		var key := "font_color" if state == "normal" else "font_" + state + "_color"
		var fg := b.get_theme_color(key)
		var bg := b.get_theme_stylebox(state)
		if fg != UI.theme_for().get_color(key,variant) or bg != UI.theme_for().get_stylebox(state,variant):
			issues.append(prefix + "снимите переопределение " + state)
		var surface := UI.PANEL
		if bg is StyleBoxFlat:
			surface = surface.blend(bg.bg_color)
		elif bg is StyleBoxTexture:
			surface = Color("dcaf68") * bg.modulate_color
		var text_light := fg.srgb_to_linear().get_luminance()
		var light := surface.srgb_to_linear().get_luminance()
		if (maxf(light,text_light)+0.05)/(minf(light,text_light)+0.05) < 4.5:
			issues.append(prefix + state + " · контраст ниже 4.5, проверьте BUTTONS в ui.gd")
	return issues

func _buttons() -> void:
	for role in ["normal","primary","danger","plain","selected"]:
		var b := UI.button("Проверить",role)
		root.add_child(b)
		var issues := inspect_button(b,role)
		_expect(issues.is_empty(), " · ".join(issues))
		b.free()

func _adapters() -> void:
	var panel := Control.new()
	root.add_child(panel)
	Interface.apply(panel)
	_expect(panel.theme.default_font == UI.face("text") and Interface.IVORY == UI.TITLE,
		"insignia/interface.gd · сохраните общие роли текста")
	var button := Button.new()
	panel.add_child(button)
	ChapterSkin.style(button,"primary")
	_expect(button.get_theme_stylebox("normal") == UI.theme_for().get_stylebox("normal","GuildPrimary"),
		"chapters/skin.gd · используйте UI.apply_button")
	_expect(ChapterSkin.title_font() == UI.face("title"),"chapters/skin.gd · используйте UI.face(title)")
	panel.free()

func _negative_examples() -> void:
	var b := UI.button("Проверить","danger")
	b.name = "Example"
	root.add_child(b)
	b.add_theme_font_size_override("font_size",12)
	_expect("Example · UI.button(..., danger) · размер TYPE.control" in inspect_button(b,"danger"),
		"Проверка должна назвать элемент и нарушенную роль")
	b.free()
	var issues := Room.check(Vector2(1280,720),Rect2(0,0,1280,72),Rect2(0,72,800,648),Rect2(800,72,480,648))
	_expect("72 / 820 / 460" in " ".join(issues), "Интерьер · проверка должна показать эталонные пропорции")
