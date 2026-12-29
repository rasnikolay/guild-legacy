extends Control

signal equip_requested(id: String)
signal close_requested()

const STORAGE_ROW := preload("res://features/equipment/storage_row.tscn")
const Blade := preload("res://features/equipment/blade.gd")
const MUTED := Color("#b6c5c6")
const GAIN := Color("#90e0b7")
const LOSS := Color("#ffad94")

@onready var _blade: Blade = %EquippedBlade
@onready var _previous_blade := Blade.new()
@onready var _name_label: Label = %EquippedName
@onready var _damage: Label = %EquippedDamage
@onready var _rows: VBoxContainer = %Rows
@onready var _scroll: ScrollContainer = %Storage
@onready var _empty: Label = %Empty
@onready var _comparison: Label = %Comparison
@onready var _values: Label = %Values
@onready var _change: Label = %Change
@onready var _message: Label = %Message
@onready var _equip: Button = %Equip
@onready var _cancel: Button = %Cancel

var _selected: Button
var _selected_id: String
var _equipped: Dictionary
var _storage: Array
var _pending := false
var _selection_tween: Tween
var _preview_tween: Tween


func _ready() -> void:
	_equip.pressed.connect(_request_equip)
	_cancel.pressed.connect(_close)
	_equip.focus_next = _equip.get_path_to(_cancel)
	_blade.add_child(_previous_blade)
	_previous_blade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_previous_blade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_previous_blade.hide()
	visibility_changed.connect(_on_visibility_changed)


func present(equipped: Dictionary, storage: Array) -> void:
	if not is_node_ready():
		await ready
	_reset_effects()
	# После ошибки родитель тоже может передать обновлённый склад.
	var exchanged: bool = _pending and equipped["id"] == _selected_id
	var preferred_id: String = _equipped["id"] if exchanged else _selected_id
	var fallback := _selected.get_index() if _pending else 0
	_clear_selection()
	_pending = false
	_equipped = equipped
	_storage = storage
	if exchanged:
		_previous_blade.wide = _blade.wide
	_blade.wide = equipped["wide"]
	_name_label.text = equipped["name"]
	_name_label.tooltip_text = _name_label.text
	_damage.text = "Урон   %d" % equipped["damage"]
	var has_items := not storage.is_empty()
	_scroll.visible = has_items
	_empty.visible = not has_items
	_comparison.visible = has_items
	%DamageTitle.visible = has_items
	%DeltaTitle.visible = has_items
	_cancel.text = "Отмена" if has_items else "Назад"
	_cancel.focus_previous = _cancel.get_path_to(_equip if has_items else _cancel)
	_cancel.focus_next = _cancel.get_path_to(_cancel)
	_cancel.focus_neighbor_top = NodePath()
	_message.text = ""
	_message.tooltip_text = ""
	_refresh_rows(preferred_id, fallback)
	_set_pending(false)
	_restore_focus()
	if exchanged and is_visible_in_tree():
		_show_exchange()


func show_error(message: String) -> void:
	_reset_effects()
	_set_pending(false)
	_message.text = message
	_message.tooltip_text = message
	_message.modulate = LOSS
	_restore_focus()


func _refresh_rows(preferred_id: String, fallback: int) -> void:
	# При обмене сохраняем кнопки и прокрутку. В выбранной строке теперь прежний клинок.
	while _rows.get_child_count() > _storage.size():
		var last := _rows.get_child(-1)
		_rows.remove_child(last)
		last.queue_free()
	if _storage.is_empty():
		return
	var index := mini(fallback, _storage.size() - 1)
	for i in _storage.size():
		if i == _rows.get_child_count():
			_add_row()
		var item: Dictionary = _storage[i]
		_fill_row(_rows.get_child(i), item)
		if item["id"] == preferred_id:
			index = i
	var bottom: Button = _rows.get_child(-1)
	bottom.focus_neighbor_bottom = bottom.focus_next
	_select(_rows.get_child(index))


func _add_row() -> void:
	var row: Button = STORAGE_ROW.instantiate()
	_rows.add_child(row)
	row.focus_entered.connect(_select.bind(row))
	row.pressed.connect(_select.bind(row))
	row.focus_next = row.get_path_to(_equip)
	row.focus_previous = row.get_path_to(_cancel)
	if row.get_index() > 0:
		var previous: Button = _rows.get_child(row.get_index() - 1)
		row.focus_neighbor_top = row.get_path_to(previous)
		previous.focus_neighbor_bottom = previous.get_path_to(row)


func _fill_row(row: Button, item: Dictionary) -> void:
	var blade: Blade = row.get_node("Blade")
	var item_name: Label = row.get_node("ItemName")
	var damage: Label = row.get_node("Damage")
	var delta: Label = row.get_node("Delta")
	blade.wide = item["wide"]
	item_name.text = item["name"]
	row.tooltip_text = item_name.text
	damage.text = str(item["damage"])
	_show_delta(delta, item["delta"])


func _show_delta(delta: Label, difference: int) -> void:
	delta.text = "+%d" % difference if difference > 0 else str(difference)
	delta.modulate = MUTED
	if difference != 0:
		delta.modulate = GAIN if difference > 0 else LOSS


func _select(row: Button) -> void:
	if _pending:
		return
	# Щелчок может дать и focus_entered, и pressed. Отметку возвращаем без повтора блика.
	row.set_pressed_no_signal(true)
	if _selected == row:
		_reveal_selection.call_deferred()
		return
	var animate := _selected != null and is_visible_in_tree()
	_clear_selection()
	var item: Dictionary = _storage[row.get_index()]
	_selected = row
	_selected_id = item["id"]
	_equip.focus_previous = _equip.get_path_to(row)
	_equip.focus_neighbor_top = _equip.focus_previous
	_cancel.focus_next = _cancel.get_path_to(row)
	_cancel.focus_neighbor_top = _cancel.focus_next
	_values.text = "%d   →   %d" % [_equipped["damage"], item["damage"]]
	_show_delta(_change, item["delta"])
	_message.text = "Надеть «%s» и вернуть прежний клинок на склад?" % row.tooltip_text
	_message.tooltip_text = _message.text
	_message.modulate = MUTED
	if animate:
		_highlight_selection()


func _clear_selection() -> void:
	if _selected == null:
		return
	_reset_selection_effect()
	_selected.set_pressed_no_signal(false)
	_selected.add_theme_stylebox_override(&"disabled", _selected.get_theme_stylebox(&"normal"))
	_selected = null
	_selected_id = ""


func _highlight_selection() -> void:
	var blade: Blade = _selected.get_node("Blade")
	_selection_tween = create_tween().set_parallel()
	_selection_tween.tween_property(blade, "gleam", 1.0, 0.26).from(0.0)
	for label: Label in [_values, _change]:
		label.pivot_offset = label.size * 0.5
		label.scale = Vector2.ONE * 0.93
		label.self_modulate.a = 0.72
		_selection_tween.tween_property(label, "scale", Vector2.ONE, 0.18).set_trans(Tween.TRANS_QUAD)
		_selection_tween.tween_property(label, "self_modulate:a", 1.0, 0.16)


func _show_exchange() -> void:
	# self_modulate меняет только новый рисунок. Прежний гаснет независимо от него.
	_previous_blade.show()
	_previous_blade.self_modulate.a = 1.0
	_blade.self_modulate.a = 0.0
	_preview_tween = create_tween().set_parallel()
	_preview_tween.tween_property(_previous_blade, "self_modulate:a", 0.0, 0.18)
	_preview_tween.tween_property(_blade, "self_modulate:a", 1.0, 0.18)
	_preview_tween.tween_property(_blade, "gleam", 1.0, 0.32).from(0.0).set_delay(0.08)
	_preview_tween.finished.connect(_previous_blade.hide)


func _reset_selection_effect() -> void:
	if _selection_tween == null:
		return
	_selection_tween.kill()
	_selection_tween = null
	var blade: Blade = _selected.get_node("Blade")
	blade.gleam = 1.0
	for label: Label in [_values, _change]:
		label.scale = Vector2.ONE
		label.self_modulate.a = 1.0


func _reset_effects() -> void:
	_reset_selection_effect()
	if _preview_tween != null:
		_preview_tween.kill()
		_preview_tween = null
		_previous_blade.hide()
		_blade.self_modulate.a = 1.0
		_blade.gleam = 1.0


func _set_pending(value: bool) -> void:
	_pending = value
	_cancel.disabled = value
	_equip.disabled = value or _selected == null
	_equip.text = "Ожидание…" if value else "Надеть"
	%CancelKey.visible = not _cancel.disabled
	%EquipKey.visible = not _equip.disabled
	if value:
		_selected.add_theme_stylebox_override(&"disabled", _selected.get_theme_stylebox(&"pressed"))
	for row: Button in _rows.get_children():
		row.disabled = value


func _on_visibility_changed() -> void:
	if is_visible_in_tree():
		_restore_focus()
	else:
		_reset_effects()


func _restore_focus() -> void:
	if not is_visible_in_tree() or _pending:
		return
	if _selected == null:
		_cancel.grab_focus()
	elif _selected.has_focus():
		_reveal_selection.call_deferred()
	else:
		_selected.grab_focus()


func _reveal_selection() -> void:
	# После прокрутки мышью повторный щелчок по строке не меняет фокус.
	if is_visible_in_tree() and _selected != null and _selected.has_focus():
		_scroll.ensure_control_visible(_selected)


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree() or not event is InputEventKey:
		return
	if event.keycode not in [KEY_ESCAPE, KEY_ENTER, KEY_KP_ENTER]:
		return
	var focus := get_viewport().gui_get_focus_owner()
	if focus != null and not is_ancestor_of(focus):
		return
	get_viewport().set_input_as_handled()
	if not event.pressed or event.echo or _pending:
		return
	if event.keycode == KEY_ESCAPE or _cancel.has_focus():
		_close()
	else:
		_request_equip()


func _request_equip() -> void:
	if _pending or _selected == null:
		return
	_reset_effects()
	_message.text = ""
	_message.tooltip_text = ""
	_set_pending(true)
	equip_requested.emit(_selected_id)


func _close() -> void:
	if not _pending:
		close_requested.emit()
