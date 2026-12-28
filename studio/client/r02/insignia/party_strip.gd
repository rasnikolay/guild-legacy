extends Control

# The host button owns input and text. This strip has no clock or run selection.
const Company := preload("res://r02/insignia/company.gd")
const Atlas := preload("res://r02/landscapes/atlas.gd")
const INK := Color("#0c1722")
const GOLD := Color("#ffcf82")
const MINT := Color("#87e3cb")
const PAPER := Color("#ede3c8")
enum State { TRAVELLING, PAUSED, REPORT }

var _slots: Array = []
var _roster: Array = []
var _members: Array[int] = []
var _scene := -1
var _picture: Texture2D
var _status := State.TRAVELLING
var _shown := false


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(164, 36)
	visibility_changed.connect(_on_strip_visibility)


func _on_strip_visibility() -> void:
	# The host reuses hidden run buttons and may show the same snapshot
	# again without calling present. Retain the scene ID, not its atlas.
	if is_visible_in_tree():
		queue_redraw()
	else:
		_picture = null


func present(hero_ids: Array, roster: Array, scene_id: int, paused: bool, returning: bool) -> void:
	# Use the full roster for colours, the five slots for order. Reports
	# without a roster or a route must not inherit either from the last run.
	var status := State.PAUSED if paused else State.TRAVELLING
	if returning:
		status = State.REPORT
	if _shown and _scene == scene_id and _slots == hero_ids and _roster == roster and _status == status:
		return
	_slots = hero_ids.duplicate()
	_roster = roster.duplicate()
	var ids: Array[String] = []
	for id in hero_ids:
		if id is String and not id.is_empty() and id not in ids:
			ids.append(id)
		if ids.size() == 3:
			break
	var colors := Company.palette(roster if not roster.is_empty() else ids)
	var members: Array[int] = []
	for id in ids:
		members.append(colors.get(id, Company.crest(id)))
	if _scene != scene_id:
		_scene = scene_id
		_picture = null
	_members = members
	_status = status
	_shown = true
	queue_redraw()


func _draw() -> void:
	if not _shown or not is_visible_in_tree():
		return
	for i in _members.size():
		var at := Vector2(15 + i * 29, 18)
		if i > 0:
			draw_line(at - Vector2(18, 0), at - Vector2(11, 0), PAPER, 2)
		Company.stamp(self, at, _members[i], 13)
	# Resolve after the host has set both visibility and the new snapshot.
	if _picture == null and _scene >= 0:
		_picture = Atlas.preview(_scene)
	if _picture != null:
		var frame := Rect2(91, 6, 46, 24)
		draw_rect(frame.grow(2), INK)
		var source := _picture.get_size()
		var extent := source * minf(frame.size.x / source.x, frame.size.y / source.y)
		draw_texture_rect(_picture, Rect2(frame.get_center() - extent * 0.5, extent), false)
		draw_rect(frame, Color("#aa9066"), false, 1)
	draw_set_transform(Vector2(152, 18))
	draw_circle(Vector2.ZERO, 11, INK, true, -1, true)
	match _status:
		State.PAUSED:
			for x in [-5, 2]:
				draw_rect(Rect2(x, -6, 3, 12), GOLD)
		State.REPORT:
			draw_rect(Rect2(-6, -7, 12, 14), PAPER)
			draw_line(Vector2(-4, -3), Vector2(4, -3), INK, 2)
			draw_line(Vector2(-4, 0), Vector2(1, 0), INK, 1)
			draw_circle(Vector2(4, 5), 3.5, Color("#af503b"))
		State.TRAVELLING:
			draw_line(Vector2(-7, 0), Vector2(6, 0), MINT, 2.6, true)
			draw_polyline(PackedVector2Array([Vector2(0, -6), Vector2(6, 0), Vector2(0, 6)]),
					MINT, 2.6, true)
	draw_set_transform(Vector2.ZERO)
