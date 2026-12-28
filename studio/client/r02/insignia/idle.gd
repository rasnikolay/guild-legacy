extends Node2D
## Тень и поза используют одну фазу. Скрытые иллюстрации не получают кадры.

const Knight := preload("res://r02/field/knight/actor.gd")
var _figure: Knight
var _seconds := 0.0
var _frame := -1


func _init(figure: Knight) -> void:
	_figure = figure
	_figure.visibility_changed.connect(_refresh)
	set_process(false)


func _ready() -> void:
	_refresh()


func _refresh() -> void:
	set_process(is_visible_in_tree() and _figure.is_visible_in_tree())
	if is_processing():
		_frame = -1
		_process(0.0)
	else:
		# Обновление снимка может скрыть и вернуть портрет в одном кадре.
		# Время видимой позы на этом не обрывается.
		queue_redraw()


func _process(delta: float) -> void:
	_seconds = fposmod(_seconds + delta, 2.0)
	var frame := floori(_seconds * 30.0)
	if frame == _frame:
		return
	_frame = frame
	_figure.pose("idle", frame / 60.0, Vector2(2,-1))
	queue_redraw()


func _draw() -> void:
	if not is_instance_valid(_figure) or not _figure.visible:
		return
	_figure.cast_on(self,_figure.position,Vector2(-0.49,0.045),0.29,0.0)
	draw_set_transform(_figure.position,0,Vector2(1,0.19))
	draw_circle(Vector2.ZERO,17 * _figure.scale.x,Color("22172a77"),true,-1,true)
	draw_set_transform(Vector2.ZERO)
