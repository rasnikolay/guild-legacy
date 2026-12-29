extends RefCounted

## Один короткий переход без сдвига элементов и изменения ввода.
## Пока новый экран получает фокус, его подписи уже можно читать.
const PAPER := Color(0.82, 0.91, 0.96, 0.84)
const PANEL := Color(0.77, 0.91, 0.94, 1.0)
var target: CanvasItem
var _tween: Tween
var _rest := Color.WHITE


func play(item: CanvasItem, reduced: bool, shade := PAPER, duration := 0.16) -> void:
	stop()
	if reduced or not item.is_visible_in_tree():
		return
	target = item
	_rest = item.modulate
	item.modulate = _rest * shade
	item.visibility_changed.connect(_visibility)
	_tween = item.create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_tween.tween_property(item, "modulate", _rest, duration)
	_tween.finished.connect(_restore)


func _visibility() -> void:
	if not target.is_visible_in_tree(): stop()


func _restore() -> void:
	if is_instance_valid(target):
		target.modulate = _rest
		target.visibility_changed.disconnect(_visibility)
	target = null
	_tween = null


func stop() -> void:
	if _tween: _tween.kill()
	_restore()
