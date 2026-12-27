extends FileDialog

# Отдельный словарь оставляет язык системы, имена файлов и игру как есть.
const DOMAIN := &"guild_archive_picker"
const WORDS := {
	"Open": "Выбрать", "Save": "Сохранить", "Cancel": "Отмена", "OK": "Готово",
	"Open a File": "Выбор сохранения", "Save a File": "Экспорт кампании",
	"Path:": "Папка", "File:": "Имя файла", "Favorites:": "Избранное",
	"Recent:": "Недавние", "Filter:": "Фильтр", "Name:": "Имя",
	"Directories & Files:": "Папки и файлы", "All Files (*.*)": "Все файлы (*.*)",
	"Go to previous folder.": "Назад", "Go to next folder.": "Вперёд",
	"Go to parent folder.": "На уровень выше", "Refresh files.": "Обновить список",
	"(Un)favorite current folder.": "Добавить в избранное или убрать из него",
	"Create a new folder.": "Новая папка", "Create Folder": "Создать папку",
	"Toggle the visibility of hidden files.": "Показать или скрыть скрытые файлы",
	"View items as a grid of thumbnails.": "Плитка", "View items as a list.": "Список",
	"Toggle the visibility of the filter for file names.": "Поиск по имени файла",
	"Sort files": "Сортировка", "Sort by Name (Ascending)": "Имя от А до Я",
	"Sort by Name (Descending)": "Имя от Я до А", "Sort by Type (Ascending)": "Тип от А до Я",
	"Sort by Type (Descending)": "Тип от Я до А",
	"Sort by Modified Time (Newest First)": "Сначала новые",
	"Sort by Modified Time (Oldest First)": "Сначала старые",
	"Could not create folder.": "Не удалось создать папку.",
	"Invalid extension, or empty filename.": "Проверьте имя и расширение файла.",
	"Delete the selected file?\nDepending on your filesystem configuration, the files will either be moved to the system trash or deleted permanently.": "Удалить выбранный файл?\nВ зависимости от системы он попадёт в корзину или будет удалён навсегда.",
}


func _enter_tree() -> void:
	if not TranslationServer.has_domain(DOMAIN):
		var phrases := Translation.new()
		phrases.locale = TranslationServer.get_locale()
		for source: String in WORDS:
			phrases.add_message(source, WORDS[source])
		TranslationServer.get_or_add_domain(DOMAIN).add_translation(phrases)
	set_translation_domain(DOMAIN)


func _ready() -> void:
	display_mode = DISPLAY_LIST
	about_to_popup.connect(_choose_directory.bind(current_dir), CONNECT_ONE_SHOT)
	for list in get_vbox().find_children("*", "ItemList", true, false):
		list.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	theme = _palette()
	_style_button(get_cancel_button(), false)
	_style_button(get_ok_button(), true)


func _style_button(button: Button, primary: bool) -> void:
	for state: String in ["normal", "hover", "pressed", "disabled"]:
		var active: bool = primary and state != "disabled"
		var fill := "d9b677" if active else "223540"
		if state in ["hover", "pressed"]:
			fill = "efd49b" if active else "344852"
		if state == "disabled":
			fill = "182730"
		var box := _panel(fill, "e6c286" if active else "546975", 10)
		box.content_margin_left = 32
		box.content_margin_right = 32
		button.add_theme_stylebox_override(state, box)
	if primary:
		for key in ["font_color", "font_hover_color", "font_pressed_color",
				"font_hover_pressed_color", "font_focus_color"]:
			button.add_theme_color_override(key, Color("271f15"))


# Вызываем только при выборе файла. Следующие открытия продолжаются в выбранной
# игроком папке. Тесты и вызывающие сцены могут заранее назначить свой каталог.
func _choose_directory(initial: String) -> void:
	if current_dir != initial:
		return
	for folder in [OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS),
			OS.get_environment("USERPROFILE" if OS.has_feature("windows") else "HOME"),
			OS.get_system_dir(OS.SYSTEM_DIR_DOWNLOADS)]:
		if folder.is_absolute_path() and DirAccess.dir_exists_absolute(folder):
			var filename := current_file
			current_dir = folder
			current_file = filename
			return


func _panel(fill: String, edge: String, inset: int = 6) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = Color(fill)
	box.border_color = Color(edge)
	box.set_border_width_all(1)
	box.set_corner_radius_all(4)
	box.set_content_margin_all(inset)
	return box


func _palette() -> Theme:
	var sheet := Theme.new()
	sheet.default_font_size = 16
	var shell := _panel("15232c", "90794f", 16)
	var frame := _panel("223540", "a68959", 4)
	frame.expand_margin_top = 42
	sheet.set_stylebox("embedded_border", "Window", frame)
	sheet.set_stylebox("embedded_unfocused_border", "Window", frame)
	sheet.set_color("title_color", "Window", Color("f5e7c7"))
	sheet.set_constant("title_height", "Window", 42)
	sheet.set_constant("close_h_offset", "Window", 30)
	sheet.set_constant("close_v_offset", "Window", 29)
	sheet.set_stylebox("panel", "AcceptDialog", shell)
	sheet.set_stylebox("panel", "FileDialog", shell)
	sheet.set_color("font_color", "Label", Color("e4c992"))
	for control in ["LineEdit", "ItemList"]:
		sheet.set_stylebox("normal" if control == "LineEdit" else "panel", control,
				_panel("0e1a22", "455661", 8))
		sheet.set_color("font_color", control, Color("f6eeda"))
	sheet.set_stylebox("selected_focus", "ItemList", _panel("423929", "e6bf78", 3))
	sheet.set_stylebox("selected", "ItemList", _panel("3e382f", "b19a70", 3))
	sheet.set_constant("v_separation", "ItemList", 10)
	sheet.set_constant("separation", "VBoxContainer", 8)
	sheet.set_constant("separation", "HBoxContainer", 7)
	for kind in ["Button", "OptionButton", "MenuButton"]:
		sheet.set_stylebox("normal", kind, _panel("223540", "526670"))
		sheet.set_stylebox("hover", kind, _panel("324854", "e7c585"))
		sheet.set_stylebox("pressed", kind, _panel("463a2a", "e7c585"))
		sheet.set_stylebox("disabled", kind, _panel("182730", "354550"))
		sheet.set_color("font_color", kind, Color("f6eedb"))
	return sheet
