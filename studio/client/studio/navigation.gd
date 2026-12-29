extends RefCounted

# Строки идут сверху вниз. Невидимые и недоступные действия не занимают место.
static func link(rows: Array) -> void:
	var visible_rows := []
	var order: Array[Control] = []
	for row in rows:
		var usable: Array[Control] = []
		for control in row:
			if not control is Control or not control.is_visible_in_tree() or control.focus_mode == Control.FOCUS_NONE:
				continue
			if control is BaseButton and control.disabled:
				continue
			usable.append(control)
			order.append(control)
		if not usable.is_empty():
			visible_rows.append(usable)
	for i in order.size():
		var node := order[i]
		node.focus_previous = node.get_path_to(order[i - 1])
		node.focus_next = node.get_path_to(order[(i + 1) % order.size()])
	for i in visible_rows.size():
		var row: Array = visible_rows[i]
		for j in row.size():
			var node: Control = row[j]
			node.focus_neighbor_left = node.get_path_to(row[maxi(0, j - 1)])
			node.focus_neighbor_right = node.get_path_to(row[mini(j + 1, row.size() - 1)])
			node.focus_neighbor_top = node.get_path_to(_near(node, visible_rows[maxi(0, i - 1)]))
			node.focus_neighbor_bottom = node.get_path_to(_near(node, visible_rows[mini(i + 1, visible_rows.size() - 1)]))


static func _near(node: Control, row: Array) -> Control:
	var x := node.get_global_rect().get_center().x
	var best: Control = row.front()
	for other: Control in row:
		if absf(other.get_global_rect().get_center().x - x) < absf(best.get_global_rect().get_center().x - x):
			best = other
	return best


static func move(owner: Control, key: Key) -> bool:
	if not is_instance_valid(owner):
		return false
	var path: NodePath
	match key:
		KEY_LEFT: path = owner.focus_neighbor_left
		KEY_RIGHT: path = owner.focus_neighbor_right
		KEY_UP: path = owner.focus_neighbor_top
		KEY_DOWN: path = owner.focus_neighbor_bottom
		_: return false
	if path.is_empty():
		return false
	var target := owner.get_node_or_null(path) as Control
	if target == null or not target.is_visible_in_tree() or (target is BaseButton and target.disabled):
		return false
	target.grab_focus()
	return true


# Tab оставляет описание доступным. Стрелка пропускает короткий текст.
static func details(event: InputEventKey, back: Button, body: RichTextLabel, first: Button = null) -> bool:
	var owner := back.get_viewport().gui_get_focus_owner()
	if event.keycode in [KEY_PAGEUP, KEY_PAGEDOWN]:
		var bar := body.get_v_scroll_bar()
		bar.value += (body.size.y - 28) * (1 if event.keycode == KEY_PAGEDOWN else -1)
		return true
	if first != null and first.visible and body.get_content_height() <= body.size.y:
		if event.keycode == KEY_DOWN and owner in [back, body]:
			first.grab_focus()
			return true
		if event.keycode == KEY_UP:
			back.grab_focus()
			return true
	if owner == body and body.get_v_scroll_bar().visible:
		var bar := body.get_v_scroll_bar()
		if event.keycode == KEY_DOWN and bar.value + bar.page < bar.max_value:
			return false
		if event.keycode == KEY_UP and bar.value > 0:
			return false
	return move(owner, event.keycode)
